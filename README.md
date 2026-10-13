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
./hermex attack                     # o que a assinatura pega e o hash sozinho não
```

Sem Nix: Elixir 1.17+ e `ffmpeg` no PATH bastam para tudo menos ML-DSA, que
exige OTP 28.1+ contra OpenSSL 3.5+.
