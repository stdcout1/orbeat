{
  description = "Orbeat - a Godot game";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    godot-mcp = {
      url = "github:Coding-Solo/godot-mcp";
      flake = false;
    };
    sculta = {
      url = "github:wrong-nebula/sculta";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      godot-mcp,
      sculta,
    }:
    let
      # Export templates from nixpkgs are only built for Linux.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      pname = "orbeat";
      version = "0.1.0";
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          godot = pkgs.godot;
          exportTemplate = pkgs.godotPackages.export-template;

          # Only the files Godot needs; keeps rebuilds from triggering on
          # unrelated edits (flake.nix, README, ...).
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [
              ./project.godot
              ./export_presets.cfg
              ./icon.svg
              ./icon.svg.import
              ./models
              ./songs/dawnline
              ./scenes
              ./scripts
              ./tests
            ];
          };

          # Sets up a throwaway HOME with the export templates where Godot looks for them.
          setupGodotHome = ''
            export HOME=$(mktemp -d)
            mkdir -p "$HOME/.local/share/godot"
            ln -s ${exportTemplate}/share/godot/export_templates "$HOME/.local/share/godot/export_templates"
          '';

          sculta-bin = pkgs.rustPlatform.buildRustPackage {
            pname = "sculta";
            version = "0.4.8-${sculta.shortRev or "dirty"}";
            src = sculta;
            cargoLock.lockFile = "${sculta}/Cargo.lock";
            cargoBuildFlags = [
              "-p"
              "sculta-cli"
              "-p"
              "sculta-mcp"
            ];
            doCheck = false;
            meta = {
              description = "Headless 3D modeling engine (CLI + MCP server)";
              homepage = "https://github.com/wrong-nebula/sculta";
              license = pkgs.lib.licenses.gpl3Plus;
              mainProgram = "sculta";
            };
          };

          godot-mcp-server = pkgs.buildNpmPackage {
            pname = "godot-mcp";
            version = "0.1.1-${godot-mcp.shortRev or "dirty"}";
            src = godot-mcp;
            npmDepsHash = "sha256-9F2QW8+IQiL+qZ4EXSq1pgk3DMmES8aAP3CAwL+fDfc=";
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postInstall = ''
              wrapProgram $out/bin/godot-mcp \
                --set-default GODOT_PATH ${pkgs.lib.getExe godot}
            '';
            meta = {
              description = "MCP server for the Godot game engine";
              homepage = "https://github.com/Coding-Solo/godot-mcp";
              license = pkgs.lib.licenses.mit;
              mainProgram = "godot-mcp";
            };
          };
        in
        {
          inherit godot godot-mcp-server;
          sculta = sculta-bin;

          race-server = pkgs.writeShellApplication {
            name = "orbeat-server";
            runtimeInputs = [ (pkgs.python3.withPackages (ps: [ ps.websockets ])) ];
            text = ''
              exec python3 -B ${./server}/orbeat.py "$@"
            '';
          };

          web-engine =
            pkgs.runCommand "orbeat-web-template-4.7.2.zip"
              {
                nativeBuildInputs = with pkgs; [
                  emscripten
                  scons
                  python3
                  pkg-config
                ];
                src = pkgs.fetchurl {
                  url = "https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/godot-4.7.2-stable.tar.xz";
                  sha256 = "a18ce0ccec3ecc40b0dd6c4f5132ca934e9fb7c2979717940ff32aee1eb35481";
                };
              }
              ''
                bash ${./tools/web/template.sh} "$out" "$src"
              '';

          web-template =
            pkgs.runCommand "orbeat-web-release-4.7.2.zip"
              {
                nativeBuildInputs = with pkgs; [
                  binaryen
                  nodejs
                  unzip
                  zip
                ];
                src = self.packages.${pkgs.stdenv.hostPlatform.system}.web-engine;
              }
              ''
                unzip -q "$src"
                cp ${./tools/web/present.cjs} present.cjs
                cp ${./tools/web/test_present.cjs} test_present.cjs
                node test_present.cjs godot.js
                node present.cjs godot.js godot.js
                export BINARYEN_CORES="$NIX_BUILD_CORES"
                wasm-opt godot.wasm -o game.wasm -Oz \
                  --enable-threads --enable-bulk-memory --enable-sign-ext \
                  --enable-nontrapping-float-to-int --enable-mutable-globals \
                  --enable-reference-types --enable-multivalue --disable-compact-imports \
                  --enable-simd --enable-exception-handling \
                  --reorder-functions --reorder-globals --reorder-locals
                mv game.wasm godot.wasm
                zip -qX "$out" godot.*
              '';

          web =
            pkgs.runCommand "orbeat-web"
              {
                inherit src;
                nativeBuildInputs = [
                  godot
                  pkgs.ffmpeg-headless
                  pkgs.brotli
                ];
              }
              ''
                cd "$src"
                bash ${./tools/web/export.sh} "$out" ${
                  self.packages.${pkgs.stdenv.hostPlatform.system}.web-template
                } vorbis
                cp scripts/ui/OFL.txt "$out/"
                cp ${./licenses}/*.txt "$out/"
              '';

          # The exported game: `nix build` / `nix run`.
          default = pkgs.stdenvNoCC.mkDerivation {
            inherit pname version src;

            nativeBuildInputs = [
              godot
              pkgs.makeWrapper
            ];

            buildPhase = ''
              runHook preBuild
              ${setupGodotHome}
              # Import assets so the .godot cache exists before exporting.
              godot --headless --import
              mkdir -p build
              # Copies nixpkgs' (already patched) template binary + writes orbeat.pck beside it.
              godot --headless --export-release "Linux" build/${pname}
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              mkdir -p $out/libexec/${pname} $out/bin $out/share/icons/hicolor/scalable/apps $out/share/applications
              # Godot finds the .pck next to the real executable (/proc/self/exe).
              cp build/${pname} build/${pname}.pck $out/libexec/${pname}/
              makeWrapper $out/libexec/${pname}/${pname} $out/bin/${pname}
              cp icon.svg $out/share/icons/hicolor/scalable/apps/${pname}.svg
              install -Dm644 scripts/ui/OFL.txt "$out/share/licenses/${pname}/OFL.txt"
              cp ${./licenses}/*.txt "$out/share/licenses/${pname}/"
              cat > $out/share/applications/${pname}.desktop <<EOF
              [Desktop Entry]
              Type=Application
              Name=Orbeat
              Exec=${pname}
              Icon=${pname}
              Categories=Game;
              EOF
              runHook postInstall
            '';

            # Godot dlopen()s audio/display/GL libs via the template's RPATH;
            # shrinking it would drop them. The template is already stripped.
            dontPatchELF = true;
            dontStrip = true;

            meta = {
              description = "Orbeat";
              mainProgram = pname;
              platforms = systems;
            };
          };
        }
      );

      checks = forAllSystems (
        pkgs:
        let
          packages = self.packages.${pkgs.stdenv.hostPlatform.system};
          game = packages.default;
        in
        {
          models-fresh =
            pkgs.runCommand "${pname}-models-fresh"
              {
                nativeBuildInputs = [
                  packages.sculta
                  pkgs.diffutils
                ];
              }
              ''
                mkdir tools "$TMPDIR/committed"
                cp ${./tools/build-models.sh} tools/build-models.sh
                ln -s ${./models} models
                bash tools/build-models.sh "$TMPDIR/generated"
                cp models/*.glb "$TMPDIR/committed/"
                diff -qr "$TMPDIR/committed" "$TMPDIR/generated"
                touch $out
              '';

          capture-guard =
            pkgs.runCommand "${pname}-capture-guard" { nativeBuildInputs = [ pkgs.ffmpeg-headless ]; }
              ''
                bash ${./tests/test_capture_guard.sh} ${./tools/check-capture.sh}
                touch $out
              '';

          race-protocol =
            pkgs.runCommand "orbeat-race-protocol"
              {
                nativeBuildInputs = [
                  pkgs.godot
                  (pkgs.python3.withPackages (ps: [ ps.websockets ]))
                ];
              }
              ''
                export HOME=$(mktemp -d)
                cp -r ${game.src} project && chmod -R u+w project && cd project
                mkdir -p tools
                cp -r ${./tools/network} tools/network
                cp -r ${./server} server
                python3 -B -m unittest discover -s server -v
                godot --headless --audio-driver Dummy --import
                python3 -B tools/network/e2e.py
                touch $out
              '';

          # GDScript unit tests, headless.
          unit-tests =
            pkgs.runCommand "${pname}-unit-tests"
              {
                nativeBuildInputs = [ pkgs.godot ];
                src = game.src;
              }
              ''
                export HOME=$(mktemp -d)
                cp -r $src project && chmod -R u+w project && cd project
                godot --headless --import
                godot --headless --path . -s res://tests/run_tests.gd
                touch $out
              '';

          # The exported binary boots and loads its song from inside the pack.
          export-runs = pkgs.runCommand "${pname}-export-runs" { } ''
            export HOME=$(mktemp -d)
            timeout 30 ${pkgs.lib.getExe game} --headless --quit-after 10 -- --preview 2>&1 | tee log
            grep -q "Orbeat started" log
            timeout 30 ${pkgs.lib.getExe game} --headless --quit-after 10 2>&1 | tee game.log
            grep -Fq "Ready: Dawnline (full.normal)" game.log
            ! grep -q "ERROR:" game.log || exit 1
            grep -q "Song: Dawnline" log
            grep -Fq "World: seed 4084081960, trip 0.777, peak 0.78" log
            touch $out
          '';

          # GDScript lint + formatting.
          gdlint = pkgs.runCommand "${pname}-gdlint" { nativeBuildInputs = [ pkgs.gdtoolkit_4 ]; } ''
            export HOME=$(mktemp -d)
            cp -r ${game.src} src && chmod -R u+w src && cd src
            gdlint scripts tests
            gdformat --check scripts tests
            touch $out
          '';

          inherit game;
          inherit (packages) race-server;
          godot-mcp = self.packages.${pkgs.stdenv.hostPlatform.system}.godot-mcp-server;
        }
      );

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = nixpkgs.lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        };
        low-latency = {
          type = "app";
          program = toString (
            pkgs.writeShellScript "orbeat-low-latency" ''
              export PULSE_PROP="''${PULSE_PROP:+$PULSE_PROP }pulse.min.req=128/48000 pulse.min.quantum=128/48000"
              exec ${nixpkgs.lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.default} \
                --audio-output-latency 3 "$@"
            ''
          );
        };
        godot-mcp = {
          type = "app";
          program = nixpkgs.lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.godot-mcp-server;
        };
        sculta-mcp = {
          type = "app";
          program = nixpkgs.lib.getExe' self.packages.${pkgs.stdenv.hostPlatform.system}.sculta "sculta-mcp";
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.godot
            pkgs.gdtoolkit_4
            pkgs.brotli
            pkgs.ffmpeg-headless
            pkgs.imagemagick
            self.packages.${pkgs.stdenv.hostPlatform.system}.godot-mcp-server
            self.packages.${pkgs.stdenv.hostPlatform.system}.sculta
          ];

          shellHook = ''
            export GODOT_PATH=${pkgs.lib.getExe pkgs.godot}
            # Make export templates available to the editor (Project > Export).
            tpl="$HOME/.local/share/godot/export_templates"
            mkdir -p "$tpl"
            for v in ${pkgs.godotPackages.export-template}/share/godot/export_templates/*; do
              [ -e "$tpl/$(basename "$v")" ] || ln -s "$v" "$tpl/$(basename "$v")"
            done
          '';
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
