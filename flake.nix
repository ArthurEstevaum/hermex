{
  description = "Hermex: gravação de áudio assinada e verificável";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Shell separado só para gerar o binário standalone. O Burrito embute
    # uma ERTS musl universal baixada do CDN dele, e a OTP que compila
    # tem que ser a MESMA versão: o passo que troca as NIFs casa
    # diretórios por nome versionado (lib/crypto-X.Y.Z), então versões
    # diferentes deixam o crypto.so do nix para trás e o binário morre
    # com "EVP_PKEY_verify_message_init: symbol not found".
    #
    # OTP 28.1 é a mais nova para a qual o CDN publica, e este canal a
    # traz pronta do cache binário — melhor que compilar Erlang do zero.
    nixpkgs-release.url = "github:NixOS/nixpkgs/nixos-25.05";
  };

  outputs =
    { nixpkgs, nixpkgs-release, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          release-pkgs = nixpkgs-release.legacyPackages.${system};

          mixHome = ''
            export MIX_HOME="$PWD/.nix-mix"
            export HEX_HOME="$PWD/.nix-hex"
            export PATH="$MIX_HOME/bin:$HEX_HOME/bin:$PATH"
          '';
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.beam28Packages.elixir_1_20
              pkgs.beam28Packages.erlang
              pkgs.ffmpeg
            ] ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.inotify-tools;

            shellHook = mixHome;
          };

          # nix develop .#release — só para `MIX_ENV=prod mix release`.
          # zig vem do unstable porque o Burrito exige a versão exata
          # 0.16.0, que o canal 25.05 não tem.
          release = pkgs.mkShell {
            packages = [
              release-pkgs.beam28Packages.elixir_1_18
              release-pkgs.beam28Packages.erlang
              pkgs.zig
              pkgs.xz
              pkgs._7zz
            ];

            shellHook = ''
              ${mixHome}
              export MIX_BUILD_PATH="$PWD/_build/release"
            '';
          };
        }
      );
    };
}
