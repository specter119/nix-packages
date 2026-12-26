{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook4,
  cairo,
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
  libsecret,
  libsoup_3,
  mesa,
  pango,
  vulkan-loader,
  wayland,
  webkitgtk_6_0,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "eta-desktop";
  version = "0.2.1-rc.1";

  src = fetchurl {
    url = "https://github.com/0xfe-project/eta/releases/download/desktop-v${finalAttrs.version}/Eta-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-8otlu1lvnQ2AcC3hs8MvvTi3NRgnNcoKGX8e5jfzu/Y=";
  };

  # The desktop bootstrap downloads a generic Linux binary if eta-host is
  # missing. Supply the host built from the same commit, patched for NixOS.
  host = fetchurl {
    url = "https://github.com/0xfe-project/eta/releases/download/v0.6.1-rc.1/eta-host-linux-x64";
    hash = "sha256-r9GjTJSBNrim8ybvueb8UobHLxzejqfraHDBp6NQMq0=";
  };

  # Preserve the embedded Bun payloads in eta-bootstrap and eta-host.
  dontStrip = true;
  dontBuild = true;

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook4
  ];

  buildInputs = [
    cairo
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

  # NSH loads its web and graphics backends dynamically. Use RUNPATH so
  # tools started by the local host do not inherit an LD_LIBRARY_PATH.
  runtimeDependencies = map lib.getLib [
    gdk-pixbuf
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-bad
    libglvnd
    libsecret
    libsoup_3
    mesa
    vulkan-loader
    wayland
    webkitgtk_6_0
  ];

  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 Eta "$out/opt/eta-desktop/Eta"
    cp -r nsh "$out/opt/eta-desktop/"
    install -Dm755 "$host" "$out/libexec/eta-host"

    install -Dm644 dev.eta.client.desktop "$out/share/applications/dev.eta.client.desktop"
    install -Dm644 dev.eta.client.png "$out/share/icons/hicolor/256x256/apps/dev.eta.client.png"
    install -Dm644 dev.eta.client.metainfo.xml "$out/share/metainfo/dev.eta.client.metainfo.xml"
    substituteInPlace "$out/share/applications/dev.eta.client.desktop" \
      --replace-fail 'Exec=Eta' "Exec=$out/bin/eta-desktop"

    runHook postInstall
  '';

  preFixup = ''
    makeWrapper "$out/opt/eta-desktop/Eta" "$out/bin/eta-desktop" \
      "''${gappsWrapperArgs[@]}" \
      --suffix PATH : "$out/libexec:${lib.makeBinPath [ xdg-utils ]}" \
      --prefix XDG_DATA_DIRS : "${mesa}/share:/run/opengl-driver/share:/usr/local/share:/usr/share" \
      --prefix LIBGL_DRIVERS_PATH : "${mesa}/lib/dri:/run/opengl-driver/lib/dri:/usr/lib/dri" \
      --prefix __EGL_VENDOR_LIBRARY_DIRS : "${mesa}/share/glvnd/egl_vendor.d:/run/opengl-driver/share/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d"
  '';

  meta = {
    description = "Desktop client for the Eta multi-agent runtime";
    homepage = "https://github.com/0xfe-project/eta";
    license = lib.licenses.mit;
    mainProgram = "eta-desktop";
    platforms = [ "x86_64-linux" ];
  };
})
