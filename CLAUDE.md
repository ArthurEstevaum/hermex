# Hermex

Hermex grava áudio do microfone em blocos, encadeia os blocos por hash e os assina, permitindo verificar a integridade de uma gravação inteira ou de um trecho recortado dela.

O nome vem do "selo hermético" da alquimia: um fecho que não pode ser violado sem deixar marca. É exatamente a propriedade que o projeto garante.

Este repositório é a **Fase 1** (PoC em Elixir) de um projeto maior de proveniência de artefatos reais:

- **Fase 1 (este repo):** CLI de gravação de áudio assinado, verificador e bateria de ataques.
- **Fase 2 (futuro):** serviço Phoenix de verificação + log de transparência append-only com timestamps.
- **Fase 3 (futuro):** app Android com chave no StrongBox + Key Attestation, assinando foto + metadados + mapa de profundidade.

O roteiro de implementação está em `PLAN.md`.

O código deve ser exemplar, mesmo que isso seja overengineering para uma PoC. Clareza arquitetural é um objetivo explícito, não um efeito colateral.

## Arquitetura

### Functional core, imperative shell

- Toda decisão (fatiar, encadear, codificar, verificar) vive em funções puras em `Hermex.Core.*`.
- O shell só move bytes: lê o microfone, chama o assinador, grava em disco, imprime na tela.
- **Regra inviolável:** módulos `Hermex.Core.*` nunca chamam `File`, `IO`, `System`, `Port`, `Process`, `:os`, `DateTime.utc_now/0`, adapters nem nada com efeito. Se precisar de tempo ou aleatoriedade, recebe como argumento.

### Ports and adapters

Cada efeito é um behaviour em `Hermex.Ports.*`, com adapters trocáveis em `Hermex.Adapters.*`:

| Port | Adapters |
|---|---|
| `Signer` | `Ed25519File`, `MlDsa65` (ML-DSA-65/FIPS 204), `Composite` (as duas, ambas exigidas), `Unsigned` (modo só-hash), futuramente TPM |
| `AudioSource` | `Ffmpeg` (microfone), `WavFile`, fake para testes |
| `Clock` | sistema, fake determinístico |
| `Store` | `Fs` (JSON Lines, append a cada bloco) |
| apresentação | `Owl` para a CLI |

Ed25519 é determinístico e sem efeitos, então poderia ficar no core. Ele fica atrás de um port porque na Fase 3 vira chamada de hardware. O critério não é só pureza, mas também "isso vai variar?".

O adapter `Unsigned` existe para o experimento comparativo: o modo só-hash é literalmente um assinador que não assina, usando exatamente o mesmo código.

### Processos só para concerns de runtime

- Processos não servem para organizar código.
- Só existe um processo de domínio: `Hermex.Recorder`, um GenServer dono do Port do ffmpeg.
- O GenServer é magro: delega para o reducer puro `Hermex.Core.RecorderState`, que tem a forma `(estado, evento) -> {estado, [comando]}`.
- Eventos: `{:audio, bytes}`, `:stop`. Comandos são **dados**, por exemplo `{:sign_and_store, record}` e `{:seal, seal}`. O GenServer apenas interpreta os comandos.

### Parse, don't validate

- Manifesto lido do disco é dado não confiável. Ele é decodificado uma única vez para structs com `@enforce_keys` e `@type t`.
- O resto do código nunca manipula mapas soltos vindos de fora.

### Erros como dados

- Tuplas tagueadas `{:ok, _} | {:error, reason}` e `with` no fluxo.
- A verificação **não** retorna booleano: retorna um `%Hermex.Core.Report{}` com status por bloco e status da sessão.

## Formato criptográfico

Estas decisões são o coração do projeto. Não simplificar sem discutir antes.

1. **Codificação canônica.** Bytes assinados usam layout binário fixo, nunca `:erlang.term_to_binary/1` (não há garantia de saída idêntica entre versões do OTP). Inteiros big-endian, tamanhos fixos, campos variáveis com prefixo de tamanho.
2. **Separação de domínio.** Toda mensagem assinada é `tag <> bytes`, com tags distintas:
   - `"hermex/v1/header"`
   - `"hermex/v1/chunk"`
   - `"hermex/v1/seal"`
3. **Cabeçalho de sessão assinado** contendo: versão do formato, identificador do algoritmo de assinatura (contra downgrade), `session_id` (16 bytes de `:crypto.strong_rand_bytes/1`, gerados no shell), chave pública, taxa de amostragem, canais, bits por amostra, amostras por bloco e início da gravação.
4. **Registro de bloco**, layout de referência:
   ```
   "HMX1" | kind::8 | session_id::16B | index::64 | captured_at_us::64 | audio_hash::32B | prev_hash::32B
   ```
   - `audio_hash = sha256(bytes do áudio do bloco)`
   - `prev_hash` do bloco 0 = `sha256(cabeçalho codificado)`; dos demais = `sha256(registro anterior codificado)`
5. **`session_id` em todo bloco**, impedindo misturar blocos de duas sessões assinadas pela mesma chave.
6. **Selo final** assinado com total de blocos e hash do último registro. Sem ele, apagar os últimos blocos não é detectável. Sessão sem selo (crash, por exemplo) é reportada como `:unsealed`, não como inválida.
7. **Timestamp é autodeclarado.** O relatório deve deixar isso explícito. Tempo confiável é responsabilidade do log da Fase 2.

### Verificação

- **Sessão completa:** assinatura do cabeçalho, de cada registro e do selo; elos da cadeia; hash de cada bloco de áudio; `session_id` e índices consecutivos; contagem bate com o selo.
- **Trecho recortado (blocos i..j):** assinatura de cada registro, elos internos ao intervalo, hashes do áudio e `session_id`. Prova que o trecho é uma fatia contígua e inalterada da sessão S, sem precisar do resto.
- Status por bloco: `:ok`, `:bad_signature`, `:audio_mismatch`, `:broken_link`, `:wrong_session`, `:out_of_order`.
- Status da sessão: `:sealed`, `:unsealed`, `:seal_mismatch`, `:truncated`.

## Estrutura de módulos

```
lib/hermex/
  core/                  # puro, sem efeitos
    session_header.ex
    chunk_record.ex      # struct + encode/decode canônico
    seal.ex
    encoding.ex          # primitivas de codificação binária
    chunker.ex           # buffer de bytes -> blocos completos
    chain.ex             # encadeamento de registros
    signed.ex            # payload + assinatura, message/1 monta tag <> encode(payload)
    level_meter.ex       # RMS do bloco, para a UI
    wav.ex               # cabeçalho RIFF para exportar (little-endian!)
    recorder_state.ex    # reducer: (estado, evento) -> {estado, [comando]}
    verifier.ex          # manifesto + áudio -> relatório
    report.ex
  ports/                 # behaviours
    signer.ex  audio_source.ex  clock.ex  store.ex
  adapters/
    signer/key_file.ex       # persistência comum de par de chaves em arquivo
    signer/ed25519_file.ex
    signer/ml_dsa65.ex       # ML-DSA-65 (FIPS 204), pós-quântico
    signer/composite.ex      # Ed25519 + ML-DSA-65, ambas exigidas
    signer/unsigned.ex
    audio_source/ffmpeg.ex  audio_source/wav_file.ex
    clock/system.ex
    store/fs.ex
  recorder.ex            # GenServer magro
  cli.ex                 # record | verify | clip | export | attack
  cli/render.ex          # apresentação com Owl
  cli/attack.ex          # cenários de adulteração nos dois modos
```

## Convenções

- `@moduledoc`, `@doc` e `@spec` em toda função pública; structs com `@enforce_keys` e `@type t`.
- Dialyzer limpo e `mix credo --strict` limpo.
- Identificadores em inglês; documentação e mensagens da CLI em português.
- Funções pequenas, pattern matching em vez de condicionais aninhadas, pipelines quando legíveis.
- Nada de `Application.get_env` dentro do core: adapters são passados como argumento ou via opções.

## Testes

- **Property-based com StreamData** para o core:
  - qualquer mutação de um byte é detectada;
  - qualquer remoção ou reordenação de blocos é detectada;
  - todo trecho contíguo de uma sessão válida é verificado como válido;
  - `encode |> decode` é identidade.
- **Teste-demonstração:** alterar um bloco e recalcular a cadeia inteira **passa** no modo `Unsigned` e **falha** no `Ed25519File`.
- `RecorderState` testado sem processos, sem microfone e sem disco.
- Mox nos behaviours para testar o shell; `Clock` fake para determinismo.

## Comandos

```
mix test
mix format --check-formatted
mix credo --strict
mix dialyzer
```

## Ambiente

- **Ambiente de desenvolvimento oficial:** `nix develop` (via `flake.nix`), Erlang/OTP 28.5.0.7 +
  Elixir 1.20.4 (`beam28Packages.erlang` / `beam28Packages.elixir_1_20` do `nixpkgs`
  `nixos-unstable`), OpenSSL 3.5.8, ffmpeg incluído como pacote. `MIX_HOME`/`HEX_HOME` são
  redirecionados para dentro do projeto no `shellHook` (a Nix Store é read-only).
- Fallback sem Nix: `asdf` (Elixir 1.17.2 / OTP 27) + `ffmpeg` via `apt`. Compila e passa os
  mesmos testes, mas **sem ML-DSA** (ver abaixo) — só serve para Ed25519 / modo `Unsigned`.
- Captura de áudio: `ffmpeg -f pulse -i default -ac 1 -ar 16000 -f s16le -`. Em 16 kHz, mono, 16 bits, 2 segundos = 64.000 bytes por bloco.
- **Assinatura pós-quântica (ML-DSA)** exige OTP 28.1+ compilado contra OpenSSL 3.5+. Verificar com
  `:crypto.info_lib()` e `:crypto.supports(:public_keys)` antes de implementar o adapter.
  No `nix develop` (OTP 28.5.0.7 / OpenSSL 3.5.8): **disponível** —
  `:mldsa44`, `:mldsa65`, `:mldsa87` em `:crypto.supports(:public_keys)`. O adapter `MlDsa65` do
  "se sobrar tempo" do `PLAN.md` é viável neste ambiente.
  No fallback `asdf` (OTP 27 / OpenSSL 3.0.13): indisponível, só `:eddsa`/`:ed25519`.
