{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook4,
  alsa-lib,
  cairo,
  dbus,
  fontconfig,
  gdk-pixbuf,
  glib,
  glib-networking,
  graphene,
  gsettings-desktop-schemas,
  gst_all_1,
  gtk4,
  harfbuzz,
  libglvnd,
  libsoup_3,
  mesa,
  pango,
  vulkan-loader,
  wayland,
  webkitgtk_6_0,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "sip";
  version = "0.5.5";

  src = fetchurl {
    url = "https://github.com/joeseesun/sip/releases/download/v${finalAttrs.version}/Sip-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-AUxii/Yy8rySWjzZBKWls4zeW2VepHe0pjRMeXfPctQ=";
  };

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook4
  ];

  buildInputs = [
    alsa-lib
    cairo
    dbus
    fontconfig
    gdk-pixbuf
    glib
    glib-networking
    graphene
    gsettings-desktop-schemas
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-libav
    gtk4
    harfbuzz
    libsoup_3
    pango
    webkitgtk_6_0
    (lib.getLib stdenv.cc.cc)
  ];

  # The NSH runtime opens WebKitGTK, GStreamer and wgpu's EGL/Vulkan/Wayland
  # backends with dlopen(), so they are absent from DT_NEEDED. Put them into the
  # RUNPATH instead of LD_LIBRARY_PATH, which would leak Nix libraries into the
  # host tools and shells the app spawns.
  runtimeDependencies = map lib.getLib [
    cairo
    fontconfig
    gdk-pixbuf
    glib
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-bad
    gtk4
    harfbuzz
    libglvnd
    libsoup_3
    mesa
    pango
    vulkan-loader
    wayland
    webkitgtk_6_0
  ];

  # wrapGAppsHook4 fills gappsWrapperArgs with GIO modules, pixbuf loaders,
  # GSettings schemas and the GStreamer plugin path; the wrapper is created
  # below because the real binary lives in opt/sip next to its nsh resources.
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/opt/sip"
    tar -xzf "$src" -C "$out/opt/sip" --strip-components=1 --no-same-owner

    install -Dm644 "$out/opt/sip/ai.qiaomu.sip.desktop" \
      "$out/share/applications/ai.qiaomu.sip.desktop"
    install -Dm644 "$out/opt/sip/ai.qiaomu.sip.png" \
      "$out/share/icons/hicolor/256x256/apps/ai.qiaomu.sip.png"
    install -Dm644 "$out/opt/sip/ai.qiaomu.sip.metainfo.xml" \
      "$out/share/metainfo/ai.qiaomu.sip.metainfo.xml"
    rm -f "$out/opt/sip/ai.qiaomu.sip.desktop" \
      "$out/opt/sip/ai.qiaomu.sip.png" \
      "$out/opt/sip/ai.qiaomu.sip.metainfo.xml"

    substituteInPlace "$out/share/applications/ai.qiaomu.sip.desktop" \
      --replace-fail 'Exec=Sip' "Exec=$out/bin/sip"

    runHook postInstall
  '';

  preFixup = ''
    # The app opens links through xdg-open; leave the user's own copy first.
    # Mesa's DRI, EGL and Vulkan drivers come from Nix with the NixOS and host
    # locations as fallbacks.
    makeWrapper "$out/opt/sip/Sip" "$out/bin/sip" \
      "''${gappsWrapperArgs[@]}" \
      --suffix PATH : "${lib.makeBinPath [ xdg-utils ]}" \
      --prefix XDG_DATA_DIRS : "${mesa}/share:/run/opengl-driver/share:/usr/local/share:/usr/share" \
      --prefix LIBGL_DRIVERS_PATH : "${mesa}/lib/dri:/run/opengl-driver/lib/dri:/usr/lib/dri" \
      --prefix __EGL_VENDOR_LIBRARY_DIRS : "${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d"
  '';

  meta = {
    description = "Desktop reader for RSS, podcasts, videos, social feeds and ebooks";
    homepage = "https://github.com/joeseesun/sip";
    license = lib.licenses.agpl3Only;
    mainProgram = "sip";
    platforms = [ "x86_64-linux" ];
  };
})
