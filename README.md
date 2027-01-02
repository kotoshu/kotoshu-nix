# kotoshu/kotoshu-nix

A Nix flake for the Kotoshu spell checker: the `kotoshu` CLI (1.0.25) and the
`kotoshu-server` HTTP API (1.2.5).

## Outputs

| Output | What it is |
|---|---|
| `packages.<system>.kotoshu` | the `kotoshu` CLI (and its 27-gem runtime closure) |
| `packages.<system>.kotoshu-server` | the `kotoshu-server` gem, `kotoshu` and the server-only gems |
| `apps.<system>.kotoshu` / `apps.<system>.kotoshu-server` | `nix run` entry points |
| `checks.<system>.kotoshu-version` | runs `kotoshu --version`, asserts `Kotoshu version 1.0.25` |
| `checks.<system>.kotoshu-server-smoke` | boots `kotoshu-server` on 127.0.0.1 and asserts `GET /` returns the server name, version 1.2.5 and kotoshu_version 1.0.25 |
| `formatter.<system>` | `nixfmt-rfc-style` |

Systems: `x86_64-linux`, `aarch64-linux`, `x86_64-darwin`, `arm64-darwin`.

## Usage

```bash
nix run github:kotoshu/kotoshu-nix#kotoshu -- --version
nix profile install github:kotoshu/kotoshu-nix#kotoshu

# the server
nix run github:kotoshu/kotoshu-nix#kotoshu-server
```

In a NixOS configuration (with the flake added as an input named `kotoshu-nix`):

```nix
environment.systemPackages = [
  inputs.kotoshu-nix.packages.${pkgs.system}.kotoshu
  inputs.kotoshu-nix.packages.${pkgs.system}.kotoshu-server
];
```

The same attribute paths work in `home-manager` `home.packages`.

After install, set up a language as usual (the download goes to the user cache,
not the Nix store):

```bash
kotoshu setup en
kotoshu check README.md
```

`kotoshu-server` runs in the foreground (port 9292 by default; see the
kotoshu-server README for `KOTOSHU_SERVER_*` variables).

## How the packages are built

Every gem is fetched from `https://rubygems.org/downloads/` by URL and SHA-256
(SRI hash) from `nix/gems.nix`, and installed with
`gem install --local --ignore-dependencies --no-document` into the package's
own gem home — no network access happens during the build.

- `nix/gems.nix` is generated from resolved `Gemfile.lock` closures of
  `gem "kotoshu", "1.0.25"` and `gem "kotoshu-server", "1.2.5"` for the four
  systems. Native components (`kotoshu`, `lutaml`, `parsanol`, `precono`,
  `leptris`, `yeptris`, `ffi`) use the published precompiled platform gem for
  the system where one exists (`x86_64-linux-gnu`, `aarch64-linux-gnu`,
  `x86_64-darwin`, `arm64-darwin`), so no Rust toolchain or C library
  dependency is needed for them.
- A few small C extensions (`bigdecimal`, `strscan`, `memo_wise`, plus
  `nio4r` and `puma` for the server) are source gems and compile against
  nixpkgs `ruby_3_3` during the build.
- The generated gem binstubs are wrapped with `makeWrapper` to run under
  Nix's Ruby with `GEM_HOME`/`GEM_PATH` pointing at the package.
- `kotoshu-server` is a self-contained bundle (its `GEM_PATH` is its own output;
  it includes the `kotoshu` gem and its closure from the same pinned list).

nixpkgs is pinned to `github:NixOS/nixpkgs/nixos-25.05`; `flake.lock` pins the
nixpkgs revision.

## Verification

CI (`.github/workflows/ci.yml`, `ubuntu-latest` → `x86_64-linux`) installs Nix
with `DeterminateSystems/nix-installer-action` and runs:

```text
nix flake check --print-build-logs
nix run .#kotoshu -- --version
```

`nix flake check` builds both packages and runs both checks (`kotoshu --version`
and the server smoke test that boots `kotoshu-server`, waits for it to listen
and asserts `GET /`). The generated `flake.lock` is uploaded as a workflow
artifact on pushes to `main`.

No Nix toolchain was available on the development machine (macOS), so the
flake was verified only through GitHub Actions on `x86_64-linux`. The
`aarch64-linux`, `x86_64-darwin` and `arm64-darwin` packages use the same
generator and pinned hashes but were not built or executed in this pass.

## Limits

- **No `onnxruntime`.** Semantic reranking and neural grammar correction are
  soft dependencies of the `kotoshu` gem and are not included in the bundle.
  Dictionary checking, ranked suggestions, language detection and the
  rule-based grammar layer work; semantic and neural-grammar features are not
  available from this flake. The server's `grammar_model: true` needs a
  `kotoshu` install with `onnxruntime`.
- Dictionaries and grammar models are not in the Nix store: `kotoshu setup
  <lang>` and `kotoshu grammar fetch <lang>` download them at run time into the
  user cache (`~/.cache/kotoshu`, or `KOTOSHU_CACHE_PATH`). Builds are fully
  offline; runtime setup is not.
- The native `kotoshu_native` accelerator is the precompiled one from the
  platform gem (covers Ruby 3.1–4.1); with nixpkgs `ruby_3_3` the 3.3 build is
  used. The pure-Ruby engine remains the fallback the gem already implements.
- `kotoshu-lsp` is not packaged here.
- The flake is not in nixpkgs; an upstream nixpkgs package has not been
  submitted.
- No NixOS module/systemd unit is included; `kotoshu-server` is a foreground
  process.

## Licence

BSD-2-Clause, same as Kotoshu.
