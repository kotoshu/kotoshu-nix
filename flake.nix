{
  description = "Nix flake for the Kotoshu spell checker CLI and HTTP server";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "arm64-darwin" ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system:
        f {
          inherit system;
          pkgs = import nixpkgs { inherit system; };
        });

      gems = import ./nix/gems.nix;
    in
    {
      packages = forAllSystems ({ pkgs, system }:
        let
          ruby = pkgs.ruby_3_3;

          # Build one self-contained gem home from pinned .gem files: every gem
          # is fetched by URL + hash, installed with `gem install --local
          # --ignore-dependencies` (no network during the build), and the
          # resulting binstubs are wrapped with Nix's ruby and GEM_HOME/GEM_PATH.
          mkBundle = { pname, version, gemList }: pkgs.stdenv.mkDerivation {
            inherit pname version;

            dontUnpack = true;

            nativeBuildInputs = [ ruby pkgs.makeWrapper ]
              ++ pkgs.lib.optional (ruby ? dev) ruby.dev;

            gemSrcs = map (g: pkgs.fetchurl { inherit (g) url hash; }) gemList;

            installPhase = ''
              runHook preInstall

              export HOME="$TMPDIR"
              mkdir -p "$out"
              export GEM_HOME="$out"
              export GEM_PATH="$out"

              for gemfile in $gemSrcs; do
                gem install --local --ignore-dependencies --no-document \
                  --install-dir "$out" "$gemfile"
              done

              mkdir -p "$out/libexec/bin"
              for binstub in "$out"/bin/*; do
                [ -e "$binstub" ] || continue
                b="$(basename "$binstub")"
                mv "$binstub" "$out/libexec/bin/$b"
                makeWrapper ${ruby}/bin/ruby "$out/bin/$b" \
                  --add-flags "$out/libexec/bin/$b" \
                  --prefix PATH : ${ruby}/bin \
                  --set GEM_HOME "$out" \
                  --set GEM_PATH "$out"
              done

              runHook postInstall
            '';
          };

          kotoshu = mkBundle {
            pname = "kotoshu";
            version = "1.0.25";
            gemList = gems.kotoshu.${system};
          };

          kotoshu-server = mkBundle {
            pname = "kotoshu-server";
            version = "1.2.5";
            gemList = gems.kotoshu-server.${system};
          };
        in
        {
          inherit kotoshu kotoshu-server;
          default = kotoshu;
        });

      apps = forAllSystems ({ system, ... }: {
        kotoshu = {
          type = "app";
          program = "${self.packages.${system}.kotoshu}/bin/kotoshu";
        };
        kotoshu-server = {
          type = "app";
          program = "${self.packages.${system}.kotoshu-server}/bin/kotoshu-server";
        };
      });

      checks = forAllSystems ({ pkgs, system, ... }:
        let
          kotoshu = self.packages.${system}.kotoshu;
          kotoshu-server = self.packages.${system}.kotoshu-server;
        in
        {
          kotoshu-version = pkgs.runCommand "kotoshu-version-check" { } ''
            version_output="$(${kotoshu}/bin/kotoshu --version)"
            echo "$version_output"
            echo "$version_output" | grep -q 'Kotoshu version 1.0.25'
            touch "$out"
          '';

          kotoshu-server-smoke = pkgs.runCommand "kotoshu-server-smoke" {
            nativeBuildInputs = [ pkgs.curl ];
          } ''
            export HOME="$TMPDIR"
            export KOTOSHU_SERVER_LAZY=1
            export KOTOSHU_SERVER_BIND=127.0.0.1
            export KOTOSHU_SERVER_PORT=39293

            ${kotoshu-server}/bin/kotoshu-server > server.log 2>&1 &
            pid=$!

            ready=
            for _ in $(seq 1 80); do
              if curl -sf -o /dev/null "http://127.0.0.1:39293/"; then
                ready=1
                break
              fi
              sleep 0.25
            done
            if [ -z "$ready" ]; then
              echo "kotoshu-server did not listen on port 39293"
              cat server.log
              kill "$pid" 2>/dev/null || true
              exit 1
            fi

            body="$(curl -sf http://127.0.0.1:39293/)"
            echo "$body"
            echo "$body" | grep -q '"name":"kotoshu-server"'
            echo "$body" | grep -q '"version":"1.2.5"'
            echo "$body" | grep -q '"kotoshu_version":"1.0.25"'

            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            touch "$out"
          '';
        });

      formatter = forAllSystems ({ pkgs, ... }: pkgs.nixfmt-rfc-style);
    };
}
