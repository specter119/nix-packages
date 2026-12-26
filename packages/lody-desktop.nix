{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  asar,
  dpkg,
  python3,
  bash,
  alsa-lib,
  at-spi2-core,
  gtk3,
  libnotify,
  libsecret,
  libgbm,
  libglvnd,
  mesa,
  libXScrnSaver,
  libXtst,
  nss,
  util-linux,
  xdg-utils,
}:

stdenvNoCC.mkDerivation {
  pname = "lody-desktop";
  version = "0.125.1";

  src = fetchurl {
    url = "https://updates.lody.ai/production/Lody-0.125.1-amd64.deb";
    hash = "sha256-QreTi72+qFy+wHtjSbcKHbftDPXHxIz0nY1tb/M0p5I=";
  };

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [
    autoPatchelfHook
    asar
    dpkg
    python3
  ];

  buildInputs = [
    alsa-lib
    at-spi2-core
    gtk3
    libnotify
    libsecret
    libgbm
    libglvnd
    mesa
    libXScrnSaver
    libXtst
    nss
    util-linux
  ];

  installPhase = ''
    runHook preInstall

    dpkg-deb -x "$src" "$out"
    mv "$out/usr/share" "$out/share"
    rmdir "$out/usr"

    # The bundled musl prebuilds can never load on glibc, and autoPatchelf
    # fails on their libc.musl dependency.
    find "$out/opt/Lody" -name '*linuxmusl*.node' -delete

    # Keep update checks, but never download or install updates into the
    # immutable Nix store.  Repacking the asar also preserves its unpacked
    # native modules and bundled CLI resources.
    app_asar="$out/opt/Lody/resources/app.asar"
    app_unpacked="$out/opt/Lody/resources/app.asar.unpacked"
    app_stage="$(mktemp -d)"
    app_out_dir="$(mktemp -d)"
    asar extract "$app_asar" "$app_stage"
    cp -a "$app_unpacked/." "$app_stage/"
    python3 ${./lody-desktop-patch-asar.py} "$app_stage"
    asar pack "$app_stage" "$app_out_dir/app.asar" \
      --unpack-dir '{resources/cli,resources/app-icons,node_modules/better-sqlite3,node_modules/zigpty}' \
      --unpack '{icon.png,icon-nightly.png,icon-nightly-tray.png}'
    rm -rf "$app_unpacked"
    mv "$app_out_dir/app.asar.unpacked" "$app_unpacked"
    mv "$app_out_dir/app.asar" "$app_asar"
    rm -rf "$app_stage" "$app_out_dir"

    # Electron uses xdg-open for shell.openExternal() on Linux.  A Nix
    # dependency does not add its binaries to PATH, so the wrapper below
    # makes xdg-open and xdg-mime available to the app and to its auth flow.
    install -d "$out/bin"
    cat > "$out/bin/lody" <<'EOF'
#!${bash}/bin/bash
set -euo pipefail

flags_file="''${XDG_CONFIG_HOME:-$HOME/.config}/lody-flags.conf"
flags=()
if [[ -r "$flags_file" ]]; then
  while IFS= read -r flag || [[ -n "$flag" ]]; do
    [[ -z "$flag" || "$flag" == \#* ]] && continue
    flags+=("$flag")
  done < "$flags_file"
fi

export PATH="${xdg-utils}/bin''${PATH:+:$PATH}"

# Electron loads libEGL/libGBM/libsecret with dlopen().  The Nix libraries
# are not visible through the host loader by default, and NixOS's Mesa
# packages look for drivers under /run/opengl-driver.  Keep the Nix graphics
# and authentication libraries together while retaining host/NixOS driver
# directories as fallbacks.
#
# libnotify belongs here too: Electron's Linux Notification implementation
# (shell/browser/notifications/linux/libnotify_notification.cc) dlopen()s
# "libnotify.so.4" and reports Notification.isSupported() === false when that
# fails, which the app surfaces as "This device does not support desktop
# notifications".  The binary is linked against Nix's glibc, so its default
# loader search path covers the Nix store but not the host's /usr/lib; adding
# libnotify to buildInputs alone is therefore not enough, it must be on the
# dlopen() search path.
export LD_LIBRARY_PATH="${libglvnd}/lib:${libgbm}/lib:${libsecret}/lib:${libnotify}/lib:${mesa}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export GBM_BACKENDS_PATH="${mesa}/lib/gbm:/run/opengl-driver/lib/gbm''${GBM_BACKENDS_PATH:+:$GBM_BACKENDS_PATH}"
export LIBGL_DRIVERS_PATH="${mesa}/lib/dri:/run/opengl-driver/lib/dri:/usr/lib/dri''${LIBGL_DRIVERS_PATH:+:$LIBGL_DRIVERS_PATH}"
export __EGL_VENDOR_LIBRARY_DIRS="${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d:/etc/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d''${__EGL_VENDOR_LIBRARY_DIRS:+:$__EGL_VENDOR_LIBRARY_DIRS}"

# Keep lody:// and ai.lody.stable:// callbacks as argv[1] so Electron can
# handle a cold-start deep link even when optional Chromium flags are configured.
if (( $# > 0 )) && [[ "$1" == lody://* || "$1" == ai.lody.stable://* ]]; then
  exec "${placeholder "out"}/opt/Lody/lodyDesktop" "$@" "''${flags[@]}"
else
  exec "${placeholder "out"}/opt/Lody/lodyDesktop" "''${flags[@]}" "$@"
fi
EOF
    chmod 0755 "$out/bin/lody"

    desktop_file="$out/share/applications/ai.lody.desktop.desktop"
    substituteInPlace "$desktop_file" \
      --replace-fail '/opt/Lody/lodyDesktop' "$out/bin/lody" \
      --replace-fail 'Icon=lodyDesktop' 'Icon=lody'

    mv "$out/share/icons/hicolor/512x512/apps/lodyDesktop.png" \
      "$out/share/icons/hicolor/512x512/apps/lody.png"

    rm -rf "$out/share/doc"

    install -Dm644 "$out/opt/Lody/LICENSE.electron.txt" \
      "$out/share/licenses/$pname/LICENSE.electron.txt"
    install -Dm644 "$out/opt/Lody/LICENSES.chromium.html" \
      "$out/share/licenses/$pname/LICENSES.chromium.html"

    runHook postInstall
  '';

  meta = {
    description = "Development platform for parallel AI agent workflows";
    homepage = "https://lody.ai";
    license = lib.licenses.unfree;
    mainProgram = "lody";
    platforms = [ "x86_64-linux" ];
  };
}
