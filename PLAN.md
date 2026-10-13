# Hermex: plano da Fase 1

Objetivo de hoje: CLI funcional que grava, verifica (sessão inteira e trecho) e demonstra a diferença entre o modo só-hash e o modo assinado. Ver `CLAUDE.md` para arquitetura e formato.

## Etapas

### 0. Setup (~20 min)
- [x] `mix new . --sup` (no diretório já existente, não em subpasta)
- [x] `flake.nix` com Elixir 1.20 / OTP 28 (`beam28Packages`) e ffmpeg — validado com `nix develop`: compila, `mix test`, `credo --strict` e `dialyzer` limpos
- [x] Deps: `stream_data`, `mox`, `jason`, `owl`, `dialyxir`, `credo`
- [x] Confirmar suporte a ML-DSA no OTP local (`:crypto.info_lib()`, `:crypto.supports()`) e anotar o resultado aqui

  **Resultado (`nix develop`, ambiente oficial):** OTP 28.5.0.7 / Elixir 1.20.4,
  `:crypto.info_lib() == [{"OpenSSL", _, "OpenSSL 3.5.8 25 Aug 2026"}]`.
  `:crypto.supports(:public_keys)` inclui `:mldsa44`, `:mldsa65`, `:mldsa87`.
  **ML-DSA disponível** — o adapter `MlDsa65` do "se sobrar tempo" abaixo é viável.

  **Fallback sem Nix (`asdf`, OTP 27 / OpenSSL 3.0.13):** sem ML-DSA, só `:eddsa`/`:ed25519`.

### 1. Core: tipos e codificação (~1h)
- [x] `Encoding` com primitivas binárias
- [x] `SessionHeader`, `ChunkRecord`, `Seal` com encode/decode canônico e tags de domínio
- [x] `Signed` (payload + signature, com `message/1` para a mensagem assinada com tag)
- [x] `Chunker`: buffer de bytes para blocos completos, preservando o resto
- [x] `Chain`: cálculo de `prev_hash` e construção dos registros
- [x] Properties: roundtrip de encode/decode; chunker não perde nem duplica bytes

### 2. Core: verificação (~1h)
- [x] `Report` com status por bloco e da sessão
- [x] `Verifier.verify_session/5` e `Verifier.verify_clip/5`
- [x] Properties de detecção: mutação de byte, remoção, reordenação, truncamento sem selo
- [x] Property: todo trecho contíguo válido é aceito

  **Decisão registrada:** `:seal_mismatch` vs `:truncated` — `:seal_mismatch` quando a
  *assinatura* do selo é inválida (selo não confiável, independente do conteúdo);
  `:truncated` quando a assinatura do selo é válida mas seu conteúdo
  (`total_chunks`/`last_record_hash`) não bate com os registros presentes (confiável,
  mas a sessão não corresponde ao que ele atesta).

  **Decisão registrada:** `signer` é sempre recebido como argumento de fora, nunca
  escolhido a partir do `alg_id` do próprio arquivo — é o que torna `alg_id` uma defesa
  real contra downgrade (`header_valid?` exige `signer.alg_id() == header.alg_id`).

### 3. Assinatura (~30 min)
- [x] Behaviour `Signer` (incluindo identificador de algoritmo)
- [x] `Ed25519File`: gera/carrega par de chaves em arquivo
- [x] `Unsigned`: assinatura vazia, verificação sempre aceita
- [x] `MlDsa65` e `Composite` (adiantados do "se sobrar tempo" — ML-DSA disponível no `nix develop`)
- [x] Teste-demonstração: recalcular a cadeia passa no `Unsigned` e falha em todo modo assinado
      (`Ed25519File`, `MlDsa65`, `Composite`) — `test/hermex/signature_demo_test.exs`

### 4. Shell (~1h)
- [x] `RecorderState` (reducer puro) + testes sem processos
- [x] Ports `Clock`, `AudioSource` e `Store` + adapters `Clock.System`
- [x] `AudioSource.Ffmpeg` via Port
- [x] `Store.Fs`: `sessions/<id>/` com `audio.raw` e `manifest.jsonl` (append a cada bloco, campos binários em base64) + `read_session/1`
- [x] `Recorder` GenServer interpretando os comandos do reducer
- [x] Supervisão: Recorder sob DynamicSupervisor (`restart: :temporary`)

  **Mox não foi usado** (é o item 1 da lista de cortes): a `AudioSource` é *push-based*,
  onde um fake escrito à mão é mais natural que expectativas de chamada, e para `Store`
  e `Signer` os adapters reais (`Fs` em `tmp_dir`, `Ed25519File`) dão asserções mais
  fortes — o teste lê a sessão do disco e passa no verificador de verdade.

  **Smoke test com ffmpeg real** (gerador `lavfi`, sem microfone): 2 blocos em 5s com
  `-re`, `audio.raw` = 2 × 64.000 bytes, `header_valid?: true`, `session_status: :sealed`.
  Tamanhos no disco batem com o layout projetado: header 83B, chunk 101B, selo 69B,
  assinatura Ed25519 64B. Sem `-re` o ffmpeg inunda o recorder (~25 mil blocos em 5s) —
  documentado no adapter, relevante para o futuro `AudioSource.WavFile`.

  **Invariante fechada:** o rabo parcial nunca vira registro, então
  `byte_size(audio.raw) == total_chunks * chunk_bytes`. `Fs.read_session/1` devolve
  `:extra_audio_bytes` para expor áudio apensado que nenhum registro cobre.

### 5. CLI (~40 min)
- [x] `LevelMeter`: RMS do bloco (validado contra o `volumedetect` do ffmpeg)
- [x] `record`: bloco ao vivo com tempo, blocos assinados e medidor de nível (Owl)
- [x] `verify`: barra de integridade colorida por bloco + tabela de falhas
- [x] `clip`: extrai e verifica blocos i..j
- [x] `attack`: roda os cenários nos dois modos e mostra o resultado em caixas
- [x] `mix escript.build` gera o binário `hermex`

  **Bug encontrado rodando a demo:** o cenário `rewrite_chain` aparecia como detectado
  no modo só-hash, contradizendo o texto da própria demonstração. O atacante simulado
  mantinha o selo antigo, e era o selo que denunciava. Um atacante que recalcula a
  cadeia também recalcula o selo (recalcular hash não exige segredo); o que ele não
  consegue é assinar. Corrigido e travado em `attack_test.exs`.

  **Ressalvas obrigatórias na saída do `verify`** (testadas em `render_test.exs`):
  timestamp é autodeclarado, a chave pública só prova consistência e não identidade,
  e o algoritmo veio do próprio arquivo quando `--alg` não é passado.

  **`--alg` é a defesa de downgrade de verdade:** verificar uma sessão ed25519 com
  `--alg unsigned` dá `CABEÇALHO INVÁLIDO` em vez de aceitar tudo.

## Se apertar o tempo, cortar nesta ordem
1. Mox (usar fakes escritos à mão)
2. Dialyzer
3. Comando `clip` na CLI (manter a função no core)

## Se sobrar tempo
- [x] Exportar a sessão como WAV

  `Hermex.Core.Wav` (puro) + `hermex export DIR [--out F] [--from I --to J] [--force]`.
  Validado contra leitor independente: o `ffprobe` reconhece como `pcm_s16le 16000 Hz`,
  e o ffmpeg decodificando o WAV devolve bytes **idênticos** ao `audio.raw` assinado —
  a exportação é sem perdas, então dá para re-verificar a partir do WAV.

  **O export verifica antes de escrever** e recusa sessão adulterada (exit 1, nenhum
  arquivo criado) a menos que venha `--force`. Entregar áudio de uma sessão adulterada
  sem avisar seria o oposto do que a ferramenta existe para fazer.

  **`clip --out` continua gravando PCM cru**, de propósito: ali o valor é o arquivo ser
  byte a byte o que foi verificado, e o cabeçalho de 44 bytes quebraria isso.

  **`Report.no_findings?/1`** nasceu aqui, para que `export` e `attack` concordem sobre
  o que conta como adulteração. Não se chama `valid?` justamente para não colapsar a
  nuance do `:unsealed`, que não é achado.
- [ ] Lib `boundary` para o compilador impedir o core de depender do shell
- [ ] Eventos `:telemetry`
- [ ] Medir overhead de assinatura por bloco (Ed25519 vs ML-DSA vs Composite) e exibir na CLI
- [ ] Chave no TPM via `tpm2-tools`
- [x] Distribuição como binário único com Burrito

  `nix develop .#release` + `MIX_ENV=prod mix release hermex` → `burrito_out/hermex_linux`
  (~15 MB). Verificado rodando com `env -i PATH=/usr/bin:/bin`, sem Erlang, Elixir
  nem ffmpeg: `attack`, e `verify` de uma sessão `ed25519+mldsa65`.

  **Por que um shell separado:** a OTP que compila tem que ser a mesma versão da
  ERTS embutida. O `Burrito.Steps.Patch.CopyERTS` troca as NIFs casando caminhos por
  nome de diretório versionado (`lib/crypto-X.Y`), então com OTP 28.5.0.7 local e
  ERTS 28.3.1 o `crypto.so` do nix sobrava e o binário morria com
  `EVP_PKEY_verify_message_init: symbol not found`. O shell `.#release` fixa OTP 28.1,
  a mais nova que o CDN do Burrito publica.

  **A ERTS do nix não serve para embutir:** fica ligada à glibc do nix store e, fora
  daquele ambiente, falha com `undefined symbol: __nptl_change_stack_perm`. A build
  musl universal do Burrito é justamente o que dá portabilidade entre distros.

  **Bug de portabilidade achado aqui:** no OTP 28.1, `:crypto.sign/5` exige a chave
  privada ML-DSA na forma documentada `{:seed | :expandedkey, bytes}`; o 28.5 aceita o
  binário cru, que era o que o adapter passava. A suíte rodando só em 28.5 nunca pegou.
  Corrigido em `MlDsa65.sign/2` (a forma com tag funciona nas duas versões).

  **Limitação:** `record` continua precisando de `ffmpeg` na máquina alvo.
