# Hermex

Grava áudio do microfone em blocos, encadeia os blocos por hash e os assina,
permitindo verificar a integridade de uma gravação inteira ou de um trecho
recortado dela.

Veja `CLAUDE.md` (arquitetura e formato) e `PLAN.md` (roteiro da Fase 1).

```
nix develop            # Elixir 1.20 / OTP 28 + ffmpeg
mix deps.get
mix test
mix escript.build
```

Se `nix develop` reclamar que `nix-command` está desabilitado, habilite flakes
uma vez (nível de usuário, sem sudo):

```
mkdir -p ~/.config/nix
echo 'experimental-features = nix-command flakes' >> ~/.config/nix/nix.conf
```

```
./hermex record --seconds 10        # grava e assina (ENTER para parar)
./hermex verify sessions/<id>       # relatório por bloco + status da sessão
./hermex clip sessions/<id> --from 2 --to 5
./hermex export sessions/<id>       # verifica e exporta WAV (recusa se adulterada)
./hermex attack                     # o que a assinatura pega e o hash sozinho não
```

Sem Nix: Elixir 1.17+ e `ffmpeg` no PATH bastam para tudo menos ML-DSA, que
exige OTP 28.1+ contra OpenSSL 3.5+.

## Binário standalone

Gera um executável único, com a ERTS embutida, que roda em máquina **sem
Erlang nem Elixir instalados**:

```
nix develop .#release
MIX_ENV=prod mix release hermex
./burrito_out/hermex_linux verify sessions/<id>
```

O shell `.#release` existe porque a OTP que compila tem que ser a mesma versão
da ERTS que o Burrito embute (ele troca as NIFs casando diretórios por nome
versionado). São ~15 MB e inclui ML-DSA-65.

Duas ressalvas:

- `record` ainda precisa de um `ffmpeg` na máquina alvo — é ele que captura o
  áudio. `verify`, `clip` e `attack` não dependem de nada externo.
- Durante o desenvolvimento, o launcher só reextrai o payload quando a versão
  muda. Para testar um binário recém-construído com a mesma versão, rode
  `./burrito_out/hermex_linux maintenance uninstall` ou apague
  `~/.local/share/.burrito`.
