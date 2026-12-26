{
  description = "POLOT: a flight simulator for FPV drones (Rust core, Godot front end)";

  # The nixpkgs the game was developed against: it has Godot 4.7.2.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/58d0d3e9d527ca7263be6a45d1f86eacdc700dab";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = pkgs.lib;

      # GStreamer, which encodes the video to QGroundControl (--video).
      gst = pkgs.gst_all_1;
      gstPlugins = lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0"
        [ gst.gstreamer gst.gst-plugins-base gst.gst-plugins-good gst.gst-plugins-bad gst.gst-plugins-ugly ];

      # The flight model and its bridge to Godot.
      library = pkgs.rustPlatform.buildRustPackage {
        pname = "polot-godot";
        version = "0.12.1";
        src = lib.fileset.toSource {
          root = ./.;
          # With the files outside crates/ that the code takes in whole
          # (include_str!).
          fileset = lib.fileset.unions [
            ./Cargo.toml
            ./Cargo.lock
            ./crates
            ./scripts/rotorflight-defaults.cli
            ./scripts/rust-licences.py
            ./godot/racing_line.gd
          ];
        };
        cargoLock.lockFile = ./Cargo.lock;
        cargoBuildFlags = [ "-p" "polot-godot" ];
        nativeBuildInputs = [ pkgs.python3 ];
        # The tests are run where the code is worked on (cargo test).
        doCheck = false;
        # With the library, the licences of the crates in it, as cargo lists
        # them from the sources it was built from: no library without them.
        installPhase = ''
          install -Dm755 target/*/release/libpolot_godot.so $out/lib/libpolot_godot.so
          mkdir -p $out/share/licenses/polot
          cargo metadata --format-version 1 --offline --filter-platform x86_64-unknown-linux-gnu > metadata.json
          python3 scripts/rust-licences.py polot-godot < metadata.json > $out/share/licenses/polot/Rust-crates.txt
          grep -q "^The licence texts the crates come with" $out/share/licenses/polot/Rust-crates.txt
        '';
      };

      # The game as Godot runs it from its project folder, its pictures,
      # sounds and shaders imported once here so that nothing has to be
      # written beside them later (the store is read-only).
      game = pkgs.stdenv.mkDerivation {
        pname = "polot";
        version = "0.12.1";
        src = lib.fileset.toSource {
          root = ./.;
          # With the radio's stations: godot/radio.gd looks for them in
          # Music/ beside the project folder.
          fileset = lib.fileset.unions [ ./godot ./Music ./LICENSE ];
        };
        nativeBuildInputs = [ pkgs.godot pkgs.coreutils ];
        dontConfigure = true;
        buildPhase = ''
          runHook preBuild
          # As in the source tree: the project in godot/, the library where
          # godot/polot.gdextension looks for it.
          # Godot from nixpkgs is the editor's build, which takes the
          # "debug" entry of that file: the one library serves as both.
          mkdir -p target/release target/debug
          cp ${library}/lib/libpolot_godot.so target/release/
          ln -s ../release/libpolot_godot.so target/debug/libpolot_godot.so
          export HOME=$TMPDIR/home
          mkdir -p $HOME
          # Godot does not always come back from an import: it is given
          # its time, and judged by what it has left behind.
          # Twice: the first pass finds the library, the second loads it,
          # and only then do the scripts that use its classes make sense.
          timeout 1800 godot --headless --path godot --import > import-1.log 2>&1 || true
          timeout 1800 godot --headless --path godot --import > import-2.log 2>&1 || true
          if grep -q 'SCRIPT ERROR' import-2.log; then
            cat import-2.log
            echo "the scripts do not load: see above"
            exit 1
          fi
          test -d godot/.godot/imported
          test -n "$(ls godot/.godot/imported | head -1)"
          # Godot's licence and those of what is built into it, from this
          # very Godot (godot/licences.gd): no package without them.
          mkdir -p licences
          godot --headless --audio-driver Dummy -s $PWD/godot/licences.gd -- --write=$PWD/licences/Godot-Engine.txt
          grep -q "Godot Engine contributors" licences/Godot-Engine.txt
          grep -q "^The licences in full" licences/Godot-Engine.txt
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p $out/share/polot $out/bin
          cp -r godot target Music $out/share/polot/
          install -Dm644 LICENSE $out/share/licenses/polot/LICENSE
          # The licences of what is in the package, where "Licences" on the
          # start screen looks for them (beside the project folder) and
          # where packages keep theirs.
          install -Dm644 LICENSE $out/share/polot/licences/POLOT-LICENSE.txt
          install -Dm644 licences/Godot-Engine.txt ${library}/share/licenses/polot/Rust-crates.txt -t $out/share/polot/licences
          install -Dm644 godot/maps/shore/LICENSE.txt $out/share/polot/licences/Shoreline-and-Ocean-Waves-LICENSE.txt
          install -Dm644 godot/maps/shore/ocean/LICENSE.txt $out/share/polot/licences/GodotOceanWaves-LICENSE.txt
          install -Dm644 godot/ui/fonts/BarlowCondensed-OFL.txt godot/ui/fonts/IBMPlexSans-OFL.txt -t $out/share/polot/licences
          for notice in $out/share/polot/licences/*.txt; do
            test -s "$notice"
            ln -s "$notice" $out/share/licenses/polot/
          done
          cat > $out/bin/polot <<SH
          #!${pkgs.runtimeShell}
          # Arguments go to the game, as with run.sh in the source tree:
          #   polot --map=res://maps/islands.tscn --drone=whoop
          # GStreamer for the video to QGroundControl (--video).
          export PATH=${lib.getBin gst.gstreamer}/bin:\$PATH
          export GST_PLUGIN_PATH_1_0=${gstPlugins}\''${GST_PLUGIN_PATH_1_0:+:\$GST_PLUGIN_PATH_1_0}
          # On a Wayland desktop the game talks to it directly, as with
          # run.sh; POLOT_DISPLAY=x11 goes through XWayland instead (under
          # Wayland the program has been seen not to end on quitting).
          driver=\''${POLOT_DISPLAY:-\''${WAYLAND_DISPLAY:+wayland}}
          exec ${pkgs.godot}/bin/godot \''${driver:+--display-driver "\$driver"} --path $out/share/polot/godot -- "\$@"
          SH
          chmod +x $out/bin/polot
          runHook postInstall
        '';
        meta = {
          description = "A flight simulator for FPV drones";
          homepage = "https://github.com/koziserek/POLOT";
          license = lib.licenses.gpl3Only;
          platforms = [ system ];
          mainProgram = "polot";
        };
      };

      # Where the firmwares are built and kept: the user's data folder.
      firmwareHome = ''''${XDG_DATA_HOME:-$HOME/.local/share}/polot/third_party'';

      # Builds Betaflight (as a separate process and in-process), ArduPilot
      # (copter, helicopter and plane), PX4 and Rotorflight for the sim, as scripts/build-*.sh do in
      # the source tree. Not a Nix build: ArduPilot's and PX4's own build
      # systems fetch their submodules and Python packages from the network,
      # some 3 GB, and take a good while.
      firmware = pkgs.writeShellApplication {
        name = "polot-firmware";
        runtimeInputs = with pkgs; [ bash coreutils git gcc gnumake python3 openssl rsync cmake ninja gnused gnugrep gawk findutils which ];
        text = ''
          export POLOT_THIRD_PARTY="${firmwareHome}"
          mkdir -p "$POLOT_THIRD_PARTY"
          # The scripts keep their patch beside them; they are run from a
          # copy, since they want to be executable files.
          work=$(mktemp -d)
          trap 'rm -rf "$work"' EXIT
          cp -r ${./scripts} "$work/scripts"
          cp -r ${./patches} "$work/patches"
          chmod -R u+w "$work"
          if [ $# -eq 0 ]; then
            set -- betaflight ardupilot px4 rotorflight
          fi
          for which in "$@"; do
            echo "=== $which"
            bash "$work/scripts/build-$which.sh"
          done
          echo "Built into $POLOT_THIRD_PARTY. Start the game with: polot-full"
        '';
      };

      # The game with every flight controller: the firmwares are looked for
      # where `polot-firmware` builds them.
      full = pkgs.writeShellApplication {
        name = "polot-full";
        text = ''
          third="${firmwareHome}"
          if [ ! -x "$third/build/betaflight_SITL.elf" ]; then
            echo "The firmwares have not been built yet. Run once:  polot-firmware" >&2
            echo "(or, without installing:  nix run github:koziserek/POLOT#firmware)" >&2
            echo "Starting with the built-in flight controller alone." >&2
          fi
          export POLOT_BETAFLIGHT_DIR="$third/build"
          export POLOT_PX4_DIR="$third/px4/build/px4_sitl_default"
          exec ${game}/bin/polot "$@"
        '';
      };
    in
    {
      packages.${system} = {
        default = game;
        polot = game;
        polot-full = pkgs.symlinkJoin {
          name = "polot-full-0.5.4";
          paths = [ full firmware game ];
          meta = game.meta // { mainProgram = "polot-full"; };
        };
        polot-firmware = firmware;
      };

      apps.${system} = {
        default = { type = "app"; program = "${game}/bin/polot"; };
        full = { type = "app"; program = "${full}/bin/polot-full"; };
        firmware = { type = "app"; program = "${firmware}/bin/polot-firmware"; };
      };

      # For working on it: cargo, Godot and what the release build needs.
      devShells.${system} = {
        default = pkgs.mkShell {
          packages = with pkgs; [ cargo rustc gcc godot cargo-zigbuild zig ];
        };

        # For the macOS build (scripts/build-release.sh --macos), made on
        # Linux for Apple Silicon. Fetched for it, each pinned by its hash:
        #  - Rust as rust-lang.org publishes it, since its standard library
        #    for macOS only fits the very compiler it was built with, and
        #    nixpkgs has neither for macOS on Linux.
        #  - The macOS SDK, for the system's frameworks; zig is the linker.
        #    POLOT_MACOS_SDK names another copy to use instead, such as a
        #    Mac's own (`xcrun --show-sdk-path` prints its place).
        #  - rcodesign, which signs the app as codesign does on a Mac.
        macos =
          let
            rustVersion = "1.99.1";
            part = name: sha256: pkgs.fetchurl {
              url = "https://static.rust-lang.org/dist/${name}.tar.xz";
              inherit sha256;
            };
            rust = pkgs.stdenv.mkDerivation {
              pname = "rust-for-macos";
              version = rustVersion;
              srcs = [
                (part "rustc-${rustVersion}-x86_64-unknown-linux-gnu" "2ff05ff9c08a90861e7f6e4065b40a8b87463b4576186fd613871c3e37f2091f")
                (part "cargo-${rustVersion}-x86_64-unknown-linux-gnu" "53f3521949404d595efb06a55c12c5658d4ed1c75566f33d3d514eaebe70bd8a")
                (part "rust-std-${rustVersion}-x86_64-unknown-linux-gnu" "109b074225bf5b9ea3820890876bfdf4ed161adbfaf94b2b4b5984c85ee5d958")
                (part "rust-std-${rustVersion}-aarch64-apple-darwin" "fe79d6ab5a0321de26463999d8c112b8ad3eafbcbcf822d66a2300b45dde1031")
              ];
              sourceRoot = ".";
              nativeBuildInputs = [ pkgs.autoPatchelfHook ];
              buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib ];
              dontConfigure = true;
              dontBuild = true;
              dontStrip = true;
              installPhase = ''
                for dir in */; do
                  patchShebangs "$dir/install.sh"
                  "$dir/install.sh" --prefix=$out --disable-ldconfig --without=rust-docs
                done
              '';
            };
            # The one in this nixpkgs passes zig arguments it does not know when
            # it links for macOS.
            cargo-zigbuild = pkgs.cargo-zigbuild.overrideAttrs (old: rec {
              version = "0.24.1";
              src = pkgs.fetchFromGitHub {
                owner = "rust-cross";
                repo = "cargo-zigbuild";
                tag = "v${version}";
                hash = "sha256-8kwrI0pPCfFoA9tEsle5X/BBtrHFcfw8cMvStHTYaz4=";
              };
              cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
                inherit src;
                hash = "sha256-pq09R4V0o99HvcnddaAkY4/0PUtMXL+BRg/nWvO+/GU=";
              };
              preCheck = (old.preCheck or "") + "export HOME=$TMPDIR\n";
            });
            sdk = pkgs.fetchzip {
              url = "https://github.com/joseluisq/macosx-sdks/releases/download/14.5/MacOSX14.5.sdk.tar.xz";
              hash = "sha256-YABLNOdte3WE8mnUm32zSlQ3lyDFQNnxXTW9gj51MX0=";
            };
          in
          pkgs.mkShell {
            packages = [ rust cargo-zigbuild ] ++ (with pkgs; [ gcc zig rcodesign godot unzip zip ]);
            shellHook = ''
              export SDKROOT="''${POLOT_MACOS_SDK:-${sdk}}"
            '';
            # The oldest macOS it starts on (Godot's own templates want 11).
            MACOSX_DEPLOYMENT_TARGET = "11.0";
          };
      };
    };
}
