{
  description = "ZMK firmware build environment for Lily58 (miryoku)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    zmk-src = {
      url = "github:AMikio/zmk";
      flake = false;
    };
  };

  outputs = {
    nixpkgs,
    zmk-src,
    ...
  }: let
    supportedSystems = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    forEachSupportedSystem = f:
      nixpkgs.lib.genAttrs supportedSystems (
        system:
          f {
            pkgs = import nixpkgs {inherit system;};
          }
      );
  in {
    devShells = forEachSupportedSystem ({pkgs}: let
      # Refuse to build from a ZMK copy other than the locked zmk-src input.
      checkZmkSrc = ''
        if [ "$(cat "$ZMK_DIR/.zmk-src" 2>/dev/null)" != "${zmk-src}" ]; then
          echo "$ZMK_DIR does not match the locked ZMK source; run zmk-setup first." >&2
          exit 1
        fi
      '';
      zmk-setup = pkgs.writeShellScriptBin "zmk-setup" ''
        set -e
        # Sync the locked ZMK source on every run, so a flake update reaches
        # the build. West-managed directories and build output are kept.
        echo "Syncing ZMK source into $ZMK_DIR from Nix store ..."
        mkdir -p "$ZMK_DIR"
        ${pkgs.rsync}/bin/rsync -a --delete --chmod=u+w \
          --exclude=/.west --exclude=/zephyr --exclude=/modules \
          --exclude=/optional --exclude=/app/build --exclude=/.zmk-src \
          ${zmk-src}/ "$ZMK_DIR/"
        cd "$ZMK_DIR"
        if [ ! -d .west ]; then
          echo "Initialising west workspace in $ZMK_DIR ..."
          west init -l app
        fi
        west update
        west zephyr-export
        echo "${zmk-src}" > .zmk-src
      '';
      zmk-clean = pkgs.writeShellScriptBin "zmk-clean" ''
        echo "Removing $ZMK_DIR/app/build ..."
        rm -rf "$ZMK_DIR/app/build"
        echo "Done."
      '';
      zmk-purge = pkgs.writeShellScriptBin "zmk-purge" ''
        echo "Removing $ZMK_DIR (west workspace + all downloaded sources) ..."
        rm -rf "$ZMK_DIR"
        echo "Done. Run zmk-setup before building again."
      '';
      zmk-build = pkgs.writeShellScriptBin "zmk-build" ''
        set -e
        ${checkZmkSrc}
        side=''${1:-left}
        out_dir="$(pwd)"
        echo "Building lily58_''${side} ..."
        cd "$ZMK_DIR/app"
        west build --pristine -b nice_nano/nrf52840 -- \
          -DSHIELD="lily58_''${side}" \
          -DZMK_CONFIG="$ZMK_CONFIG" \
          -DDTS_EXTRA_CPPFLAGS="-DMIRYOKU_KEYBOARD_LILY58"
        cp "$ZMK_DIR/app/build/zephyr/zmk.uf2" "$out_dir/lily58_''${side}.uf2"
        echo "Firmware: $out_dir/lily58_''${side}.uf2"
      '';
      zmk-build-settings-reset = pkgs.writeShellScriptBin "zmk-build-settings-reset" ''
        set -e
        ${checkZmkSrc}
        out_dir="$(pwd)"
        echo "Building lily58 settings reset firmware..."
        cd "$ZMK_DIR/app"
        west build --pristine -b nice_nano/nrf52840 -- \
          -DSHIELD="settings_reset" \
          -DZMK_CONFIG="$ZMK_CONFIG" \
          -DDTS_EXTRA_CPPFLAGS="-DMIRYOKU_KEYBOARD_LILY58"
        cp "$ZMK_DIR/app/build/zephyr/zmk.uf2" "$out_dir/lily58_settings_reset.uf2"
        echo "Firmware: $out_dir/lily58_settings_reset.uf2"
      '';
    in {
      default = pkgs.mkShell {
        packages = with pkgs; [
          gcc-arm-embedded
          cmake
          ninja
          dtc
          git
          (python3.withPackages (ps:
            with ps; [
              west
              pyelftools
              pyyaml
              packaging
              colorama
            ]))
          zmk-setup
          zmk-build
          zmk-clean
          zmk-purge
          zmk-build-settings-reset
        ];

        env = {
          ZEPHYR_TOOLCHAIN_VARIANT = "gnuarmemb";
          GNUARMEMB_TOOLCHAIN_PATH = "${pkgs.gcc-arm-embedded}";
        };

        shellHook = ''
          export ZMK_DIR="''${ZMK_DIR:-''${XDG_CACHE_HOME:-$HOME/.cache}/zmk}"
          export ZMK_CONFIG="''${ZMK_CONFIG:-$(realpath .)/config}"

          echo
          echo "ZMK build environment ready."
          echo "  ZMK_DIR    = $ZMK_DIR"
          echo "  ZMK_CONFIG = $ZMK_CONFIG"
          echo
          echo "  zmk-setup               — set up or refresh the west workspace (run after a flake update)"
          echo "  zmk-build [left|right]  — build Lily58 firmware (default: left)"
          echo "  zmk-clean               — remove build artifacts"
          echo "  zmk-purge               — remove entire ZMK workspace (frees disk space; requires zmk-setup to rebuild)"
          echo
        '';
      };
    });
  };
}
