{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  dpkg,
  makeWrapper,
  alsa-lib,
  curl,
  libglvnd,
  libxcb,
  libxkbcommon,
  mesa,
  vulkan-loader,
  wayland,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "crommacode";
  version = "1.0.41";

  # dl.cromma.ai/code/stable/ always serves the latest build, so pin the
  # per-version artifact that latest.json names instead.
  src = fetchurl {
    url = "https://dl.cromma.ai/code/artifacts/${finalAttrs.version}/CrommaCode-${finalAttrs.version}-linux-amd64.deb";
    hash = "sha256-emX4fFTBH0NXIaGfN0Ce0n/900YGlt4F9tKor+/nl5Y=";
  };

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
    makeWrapper
  ];

  buildInputs = [
    alsa-lib
    libxcb
    libxkbcommon
    (lib.getLib stdenv.cc.cc)
  ];

  # wgpu finds its backends with dlopen(), so neither library is in NEEDED and
  # buildInputs alone would not put them on any search path. They go into the
  # binaries' RUNPATH instead of LD_LIBRARY_PATH, which would leak Nix
  # libraries into the coding CLIs the app spawns.
  runtimeDependencies = map lib.getLib [
    libglvnd
    vulkan-loader
    wayland
  ];

  installPhase = ''
    runHook preInstall

    dpkg-deb -x "$src" "$out"
    mv "$out/usr/share" "$out/share"
    # usr/bin/crommacode is an absolute symlink to /opt/crommacode, which does
    # not exist here; the wrapper below takes its place.
    rm -rf "$out/usr"

    # cromma-bees shells out to curl for the update manifest and to xdg-open
    # for links. Neither is on a nix build's PATH, and the user's own copies of
    # git, gh and node stay first in line for the CLIs the app launches.
    #
    # wgpu prefers Vulkan and falls back to EGL/GL. Vulkan reads its ICD
    # manifests from XDG_DATA_DIRS and EGL its vendor JSONs from
    # __EGL_VENDOR_LIBRARY_DIRS; neither variable has a default that covers
    # NixOS and a plain distro at once, so both known locations are listed
    # after Nix's mesa.
    makeWrapper "$out/opt/crommacode/cromma-bees" "$out/bin/crommacode" \
      --suffix PATH : "${lib.makeBinPath [ curl xdg-utils ]}" \
      --prefix XDG_DATA_DIRS : "${mesa}/share:/run/opengl-driver/share:/usr/local/share:/usr/share" \
      --prefix LIBGL_DRIVERS_PATH : "${mesa}/lib/dri:/run/opengl-driver/lib/dri:/usr/lib/dri" \
      --prefix __EGL_VENDOR_LIBRARY_DIRS : "${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d"

    substituteInPlace "$out/share/applications/ai.cromma.bees.desktop" \
      --replace-fail '/opt/crommacode/cromma-bees' "$out/bin/crommacode"

    runHook postInstall
  '';

  meta = {
    description = "Gamified desktop for coding agents, with a game view and a swarm of worker agents";
    homepage = "https://cromma.ai/code";
    license = lib.licenses.unfree;
    mainProgram = "crommacode";
    platforms = [ "x86_64-linux" ];
  };
})
