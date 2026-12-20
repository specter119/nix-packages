{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  dpkg,
  makeWrapper,
  patchelfUnstable,
  wrapGAppsHook4,
  cairo,
  fontconfig,
  gdk-pixbuf,
  glib,
  glib-networking,
  gsettings-desktop-schemas,
  gst_all_1,
  gtk4,
  gtk4-layer-shell,
  harfbuzz,
  libglvnd,
  libsecret,
  libsoup_3,
  libx11,
  mesa,
  pango,
  ripgrep,
  vulkan-loader,
  webkitgtk_6_0,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "see";
  version = "0.4.5";

  src = fetchurl {
    url = "https://github.com/wibus-wee/see/releases/download/v${finalAttrs.version}/see_${finalAttrs.version}_amd64.deb";
    hash = "sha256-xtyVT12u7F6fHasWJ4ofFJXtra0QvkPv0o3YgKtPA6o=";
  };

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
    makeWrapper
    wrapGAppsHook4
  ];

  buildInputs = [
    cairo
    fontconfig
    gdk-pixbuf
    glib
    glib-networking
    gsettings-desktop-schemas
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-libav
    gtk4
    gtk4-layer-shell
    harfbuzz
    libsecret
    libsoup_3
    libx11
    pango
    vulkan-loader
    webkitgtk_6_0
  ];

  # The Go binary loads these with dlopen() through purego, so they are not in
  # NEEDED and buildInputs alone would not put them on any search path. Put
  # them into the binary's RUNPATH instead of LD_LIBRARY_PATH, which would leak
  # Nix libraries into the shells and host tools the app spawns.
  runtimeDependencies = map lib.getLib [
    cairo
    fontconfig
    gdk-pixbuf
    glib
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-bad
    gtk4
    gtk4-layer-shell
    harfbuzz
    libglvnd
    libsecret
    libsoup_3
    libx11
    mesa
    pango
    vulkan-loader
    webkitgtk_6_0
  ];

  # Let wrapGAppsHook4 populate gappsWrapperArgs (GIO modules, pixbuf loaders,
  # GSettings schemas, GStreamer plugins), then create the wrapper ourselves:
  # the real binary lives in opt/see with its resources and libghostty-vt.so.
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    dpkg-deb -x "$src" "$out"
    mv "$out/usr/share" "$out/share"
    rmdir "$out/usr"

    substituteInPlace "$out/share/applications/see.desktop" \
      --replace-fail 'Exec=/opt/see/see' "Exec=$out/bin/see"

    runHook postInstall
  '';

  preFixup = ''
    # patchelf 0.15.2 relocates .dynamic into the read-only segment when it adds
    # a RUNPATH to this Go binary, which crashes the loader at startup. use the
    # newer tool for autoPatchelfHook instead.
    export PATH="${patchelfUnstable}/bin:$PATH"

    # The app shells out to ripgrep for workspace search and to xdg-open for
    # links; keep the user's own copies first on PATH.
    makeWrapper "$out/opt/see/see" "$out/bin/see" \
      "''${gappsWrapperArgs[@]}" \
      --suffix PATH : "${lib.makeBinPath [ ripgrep xdg-utils ]}" \
      --prefix XDG_DATA_DIRS : "${mesa}/share:/run/opengl-driver/share:/usr/local/share:/usr/share" \
      --prefix LIBGL_DRIVERS_PATH : "${mesa}/lib/dri:/run/opengl-driver/lib/dri:/usr/lib/dri" \
      --prefix __EGL_VENDOR_LIBRARY_DIRS : "${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d"
  '';

  meta = {
    description = "Native code reader with file tree, search, Git diffs, PR review and an embedded terminal";
    homepage = "https://github.com/wibus-wee/see";
    license = lib.licenses.mit;
    mainProgram = "see";
    platforms = [ "x86_64-linux" ];
  };
})
