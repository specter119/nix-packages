{
  description = "Personal Nix packages not covered by nixpkgs defaults";

  inputs = {
    # A tarball instead of the github fetcher, whose codeload 302 times out here.
    # This channel URL redirects to an immutable releases.nixos.org URL, so the lock
    # records a rev; the USTC mirror URL has none and its content changes in place,
    # which breaks the locked narHash. Binary caches are configured separately.
    nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";
    arke-packages = {
      url = "github:Koimsurai/arke-packages";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { arke-packages, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      voxtypeOverlay = import ./overlays/voxtype.nix;
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [ voxtypeOverlay ];
      };
      # Separate instance so the CUDA architecture setting stays out of the other packages.
      #
      # cudaCapabilities drives CMAKE_CUDA_ARCHITECTURES, so it must name the GPU that
      # will *run* the binary: 12.0 = Blackwell (sm_120, RTX PRO 4500 / 50-series),
      # 7.5 = Turing (sm_75, RTX 2080 Ti). It cannot be auto-detected: nix builds are
      # sandboxed without /dev/nvidia*, and CMAKE_CUDA_ARCHITECTURES=native would probe
      # the build host (or fail) instead of the host that runs the result. ggml rewrites
      # a plain 12X to 12Xa (Blackwell FP4 tensor cores are arch-specific), so "12.0"
      # is enough and no -real/-virtual suffix is needed here.
      cudaCapabilities = [ "12.0" ];
      cudaPkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          inherit cudaCapabilities;
        };
      };
      # nodejs_latest (26.x in the locked nixpkgs) is not in the binary cache and
      # only builds the web UI, so use the cached LTS instead.
      llama-cpp-cuda = cudaPkgs.llama-cpp.override {
        cudaSupport = true;
        nodejs_latest = cudaPkgs.nodejs_22;
      };
      # The CUDA libraries have RUNPATH /run/opengl-driver/lib, which only exists on
      # NixOS. On this WSL host the driver lives in /usr/lib/wsl/lib, and without it
      # no CUDA device is found. Wrapping keeps the cached build; the original
      # binaries still run from their own store path, where ggml finds its backends.
      llama-cpp = pkgs.symlinkJoin {
        name = "llama-cpp-${llama-cpp-cuda.version}";
        paths = [ llama-cpp-cuda ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          for f in $out/bin/*; do
            case "$f" in *.so|*.so.*) continue ;; esac
            [ -x "$f" ] && [ ! -d "$f" ] || continue
            wrapProgram "$f" --suffix LD_LIBRARY_PATH : /usr/lib/wsl/lib
          done
        '';
        inherit (llama-cpp-cuda) meta version;
      };
      # fastfetch counts nix packages by spawning the host's nix-store, which inherits
      # the wrapper's LD_LIBRARY_PATH. With a distro-packaged Nix, nixpkgs' libsqlite3
      # needs a newer glibc than the host has, so nix-store fails and nix packages count
      # as 0. sqlite only serves rpm and soar package counts. The shell wrapper keeps the
      # local rebuild of this wrapper free of a C toolchain.
      fastfetch = pkgs.fastfetch.override {
        sqliteSupport = false;
        makeBinaryWrapper = pkgs.makeWrapper;
      };
      damask-solvers = pkgs.callPackage ./packages/damask-solvers.nix { };
      python-damask = pkgs.python3Packages.callPackage ./packages/python-damask.nix { };
      damask = pkgs.callPackage ./packages/damask.nix {
        inherit damask-solvers python-damask;
      };
      # Non-NixOS desktops can lack a Vulkan ICD usable with the store loader.
      # Add a software fallback without replacing the user's hardware drivers.
      arke = arke-packages.packages.${system}.arke.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          wrapProgram "$out/bin/arke" \
            --suffix VK_ADD_DRIVER_FILES : "${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json"
        '';
      });
      eta-desktop = pkgs.callPackage ./packages/eta-desktop.nix { };
      lody-desktop = pkgs.callPackage ./packages/lody-desktop.nix { };
      crommacode = pkgs.callPackage ./packages/crommacode.nix { };
      maka = pkgs.callPackage ./packages/maka.nix { };
      pokebonk = pkgs.callPackage ./packages/pokebonk.nix { };
      see = pkgs.callPackage ./packages/see.nix { };
      sip = pkgs.callPackage ./packages/sip.nix { };
      watt-toolkit = pkgs.callPackage ./packages/watt-toolkit.nix { };
      comsol = pkgs.callPackage ./packages/comsol { };
      abaqus6145 = pkgs.callPackage ./packages/abaqus { version = "6.14-5"; };
      abaqus2022 = pkgs.callPackage ./packages/abaqus { version = "2022"; };
      abaqus2024 = pkgs.callPackage ./packages/abaqus { version = "2024"; };
      materials-studio = pkgs.callPackage ./packages/materials-studio { };
      msc-marc = pkgs.callPackage ./packages/msc-marc { };
      # Defaults to Fluent + Mechanical APDL + ICEM CFD + the Parasolid import
      # kernel. Other selections go through `.override { products = [ ... ]; }`
      # using the installer's own cmdswitch names; "all" installs the complete
      # ~170 GiB tree.
      ansys2026r1 = pkgs.callPackage ./packages/ansys { };
      # The overlay enables ONNX engines, so pkgs.voxtype already is the ONNX
      # build; no variant here differs in engine. ALSA searches ALSA_PLUGIN_DIR
      # only, and nothing sets it outside NixOS, so a host whose microphone is
      # reachable only through PulseAudio (WSLg) needs the PulseAudio plugin on
      # that path.
      voxtype-pulse = pkgs.symlinkJoin {
        name = "voxtype-pulse-${pkgs.voxtype.version}";
        paths = [ pkgs.voxtype ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/voxtype \
            --set-default ALSA_PLUGIN_DIR ${pkgs.alsa-plugins}/lib/alsa-lib
        '';
        inherit (pkgs.voxtype) meta version;
      };
    in {
      overlays.default = voxtypeOverlay;

      # Re-export the upstream module without enabling any host services here.
      nixosModules.arke = arke-packages.nixosModules.arke;

      packages.${system} = {
        inherit arke damask eta-desktop fastfetch llama-cpp lody-desktop crommacode maka pokebonk see sip comsol
          voxtype-pulse watt-toolkit abaqus6145 abaqus2022 abaqus2024 materials-studio msc-marc
          ansys2026r1;
      };
    };
}
