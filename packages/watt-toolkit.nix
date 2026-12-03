{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  runtimeShell,
  fontconfig,
  icu,
  openssl,
  krb5,
  dbus,
  libx11,
  libice,
  libsm,
  libxcursor,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libglvnd,
  mesa,
  nss,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "watt-toolkit";
  version = "3.3.0";

  # 3.3.0 is the first NativeAOT release: one self-contained executable plus the
  # Accelerator sub-process, no bundled .NET runtime tree. Upstream publishes no
  # .deb/.rpm/AppImage for 3.x, only this tarball.
  src = fetchurl {
    url = "https://github.com/BeyondDimension/SteamTools/releases/download/${finalAttrs.version}/Steam%2B%2B_v${finalAttrs.version}_linux_x64_aot.tgz";
    hash = "sha256-4P1Dj9Z2T58m7URYqsbIlov8ZZsKlrzHnU+81ZImH+E=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];

  # Only what the ELF headers ask for: libfontconfig (SkiaSharp) and the C++
  # runtime of the SkiaSharp/HarfBuzzSharp prebuilds. libgcc_s and libstdc++ are
  # taken from here rather than from a transitive dependency's closure.
  buildInputs = [
    stdenv.cc.cc.lib
    fontconfig
  ];

  # Libraries the app opens with dlopen(), so they never appear in DT_NEEDED and
  # autoPatchelfHook cannot find them. They go into the RUNPATH instead of
  # LD_LIBRARY_PATH, which would leak Nix libraries into child processes such as
  # the host Steam client or the shell spawned for root operations.
  #
  # Deliberately absent: gtk3/libglib (the GTK file chooser is one option among
  # several; a run maps neither libgtk-3 nor libglib-2.0), vulkan-loader (the X11
  # backend only offers GLX, EGL and software rendering) and glib's gsettings
  # (the app shells out to the host's, which is what actually sees the host
  # schemas).
  runtimeDependencies = map lib.getLib [
    icu # NativeAOT globalization: libicuuc.so / libicui18n.so
    openssl # System.Net.Security: libssl.so
    krb5 # libgssapi_krb5.so.2
    dbus # tray icon and notifications: libdbus-1.so.3
    libx11
    libice
    libsm
    libxcursor
    libxext
    libxfixes
    libxi
    libxrandr
    libglvnd # libEGL.so.1 / libGL.so.1
    mesa # libEGL_mesa.so.0, libgallium, libgbm
  ];

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/watt-toolkit
    tar -xzf "$src" -C $out/opt/watt-toolkit --no-same-owner

    # Compile-time SQLite static archives, one per executable; nothing loads
    # them at run time (the dynamic libe_sqlite3.so stays).
    rm -f $out/opt/watt-toolkit/libe_sqlite3.a \
      $out/opt/watt-toolkit/modules/Accelerator/libe_sqlite3.a

    # The GUI calls exactly one thing from script/: "environment_check.sh -c",
    # which must exit 200 when certutil is available (see
    # AcceleratorPageViewModel.EnvironmentCheck*). Every other branch of the
    # upstream script installs distro packages through sudo, which does not
    # apply here, so the installers are dropped and only the probe is kept.
    rm -rf $out/opt/watt-toolkit/script
    install -d $out/opt/watt-toolkit/script
    cat > $out/opt/watt-toolkit/script/environment_check.sh <<'EOF'
#!${runtimeShell}
# Probe used before the Accelerator starts: 200 means certutil is usable.
# Anything but -c is the upstream installer path and has no meaning here.
if [ "$1" != "-c" ]; then
  exit 0
fi
if command -v certutil >/dev/null; then
  exit 200
fi
echo "certutil is required to install the root certificate" >&2
exit 1
EOF
    chmod 0755 $out/opt/watt-toolkit/script/environment_check.sh

    # LinuxPlatformServiceImpl.GetAppHostPath() resolves exactly this file, and
    # it is what the GUI runs as root:
    #   pkexec <appdir>/Steam++.sh linux -ceri <app data dir>
    # pkexec needs an executable script at an absolute path, and the store copy
    # is 0555, so no chmod ever happens at run time.
    cat > $out/opt/watt-toolkit/Steam++.sh <<'EOF'
#!${runtimeShell}
exec "${placeholder "out"}/opt/watt-toolkit/Steam++" "$@"
EOF
    chmod 0755 $out/opt/watt-toolkit/Steam++.sh

    # The desktop entry and icon are installed under the application id used by
    # upstream (net.steampp.app); the icon is 512x512 upstream.
    install -Dm644 $out/opt/watt-toolkit/Icons/Watt-Toolkit.png \
      $out/share/icons/hicolor/512x512/apps/net.steampp.app.png

    # StartupWMClass=Steam++ matches the real WM_CLASS, and no MimeType is
    # declared because upstream registers no URL handler; the arguments are
    # CLI sub-commands ("-clt", "linux", ...), so no %U either.
    install -d $out/share/applications
    cat > $out/share/applications/net.steampp.app.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Watt Toolkit
Comment=Steam toolbox
Comment[zh_CN]=一个开源跨平台的多功能 Steam 工具箱
Exec=$out/bin/watt-toolkit
Icon=net.steampp.app
Categories=Network;Utility;
Keywords=Steam;Steam++;WattToolkit;
StartupWMClass=Steam++
Terminal=false
EOF

    # certutil (nss) and xdg-open are resolved through PATH. Deliberately not
    # wrapped in:
    # - glib: the app shells out to "gsettings" for the system proxy, and a Nix
    #   gsettings would not see the host's schemas;
    # - polkit: pkexec from the store cannot be setuid;
    # - libcap: "pkexec setcap" on a store file cannot succeed.
    # Mesa looks for drivers under /run/opengl-driver on NixOS only, so keep the
    # Nix paths first and the NixOS/host ones as fallbacks (as pokebonk.nix).
    # VK_DRIVER_FILES is left untouched so the Vulkan loader keeps the host's
    # ICDs; Avalonia's X11 backend only offers GLX, EGL and software rendering.
    makeWrapper $out/opt/watt-toolkit/Steam++ $out/bin/watt-toolkit \
      --prefix PATH : ${lib.makeBinPath [ nss.tools xdg-utils ]} \
      --prefix GBM_BACKENDS_PATH : "${mesa}/lib/gbm:/run/opengl-driver/lib/gbm" \
      --prefix LIBGL_DRIVERS_PATH : "${mesa}/lib/dri:/run/opengl-driver/lib/dri" \
      --prefix __EGL_VENDOR_LIBRARY_DIRS : "${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d"

    runHook postInstall
  '';

  meta = {
    description = "Steam toolbox for account, library and network acceleration";
    homepage = "https://steampp.net";
    license = lib.licenses.gpl3Only;
    mainProgram = "watt-toolkit";
    platforms = [ "x86_64-linux" ];
  };
})
