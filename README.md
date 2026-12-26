# Personal Nix Packages

This flake builds packages that are missing from nixpkgs or need non-default
build options. It also re-exports Arke's optional NixOS module. Host configuration
and package installation are managed elsewhere.

## Packages

Experimental migration from `amr` (not yet verified end-to-end):

- `abaqus6145`, `abaqus2022`, `abaqus2024`: Abaqus installers using local,
  non-redistributable media via `requireFile`. All three packages build and
  report their versions; CAE, licensed execution and solver jobs have not been
  verified. The 2024 support diagnostic has known failures.
  For the exact filenames, hashes and commands see `packages/abaqus/default.nix`.
- `materials-studio`: an FHS environment for a separately installed Materials
  Studio 2017; the application itself is not managed by Nix. See
  `packages/materials-studio/README.md`.
- `msc-marc`: Marc/Mentat 2024.2 with a sandboxed Intel oneAPI 2024.2
  (classic `ifort`, no BaseKit), Marc-bundled MKL, HDF5 1.14.6 built with
  `ifort`/`icx`, and DAMASK 3.0.2 patches. Verified: `ifort -V`, `h5fc`
  end-to-end Fortran I/O, `run_marc -h`, DAMASK scripts patched. Not verified:
  licensed solver runs, Mentat GUI, `comp_damask` execution. See
  `packages/msc-marc/default.nix` and `packages/oneapi-2024-work/README.md`.

- `ansys2026r1`: Ansys 2026 R1 (26.1) from the 13-disc Linux media, installed
  by Ansys' own `INSTALL -silent` inside an FHS root. The media is 13 ISO
  images (~98 GiB) that must be added to the store first, because they are not
  redistributable:

  ```sh
  for i in $(seq 1 13); do
    nix-store --add-fixed sha256 /path/to/ANSYS2026R1_LINX64_DISK$i.iso
  done
  ```

  Pass the real files, not symlinks. `nix-store --gc` collects them again:
  they are fixed-output paths with no root of their own, so re-add them after a
  collection.

  The default selection is Fluent, Mechanical APDL, ICEM CFD and the Parasolid
  import kernel. Narrow or widen it with the installer's own `cmdswitch` names,
  for example `.override { products = [ "fluent" "cfx" ]; }`, or use `"all"`
  for the complete ~170 GiB tree. `knownProducts` in
  `packages/ansys/default.nix` lists all 58 names the 2026 R1 manifests define,
  and an unknown name fails at evaluation time rather than mid-install.
  `includeHelp = false` drops the bundled documentation.

  The build does not trust `manifest/linx64/*.xml` to describe a product's
  dependencies: it lists 41 archives for Mechanical APDL where the installer
  actually unpacks 93. Instead it runs the installer once against the media
  skeleton without any payload, reads the archive list the installer logs, and
  stages exactly those archives from the right disc. Only the required media
  ever reaches the build directory.

  Verified: `nix build .#ansys2026r1` and `.shell`, `ansys2026r1 mapdl -v`
  reporting 2026 R1 / Build 26.1, `ansys2026r1 list`, `fluent 3ddp -g` starting
  the solver up to the licensing check, and GUI startup (below). The runtime
  shell also carries a C toolchain for Fluent's compiled UDFs (`gcc 16.2.0`
  builds and runs a test program). Not verified: licensed solver runs, MAPDL's
  on-screen GUI window (blocked before window creation by the licence check),
  and products outside the default selection.

  `ansys2026r1 list` reports which entry points this build contains.
  Desktop entries are generated for whichever products are actually installed
  (`share/applications/ansys2026r1-*.desktop`, with icons under
  `share/icons/hicolor/*/apps/`), so a narrower `products` selection
  simply yields fewer entries.

  GUI startup was verified by launching each product in an Xvfb server with a
  real renderer and confirming a top-level window via `xwininfo -root -tree`:

  | command | result |
  |---|---|
  | `fluent` | "Fluent Launcher 2026 R1", 853x530 |
  | `runwb2` | "Ansys Workbench Products", 800x480 |
  | `cfdpost` | "Ansys CFD-Post", 924x393 |
  | `icemcfd` | "ICEM CFD 2026 R1" splash + "ICEM CFD Model", 1088x680 |
  | `ensight` | "EnSight 2026 R1 :: (no data currently loaded)", 954x680 |

  `mapdl -g` reaches the GUI but exits at the licensing check; its whole Motif
  and OpenGL stack (`libXm.so.4`, `libXp.so.6`, `libGL.so.1`, `libXt.so.6`)
  resolves inside the FHS root and the log carries no graphics error, so
  Mechanical APDL's GUI is expected to work once a licence is reachable. It has
  not been seen on screen for that reason. `turbogrid` and `ansysedt` are not
  part of the default selection, so they are reported as missing rather than
  tested.

  Two environment details are what make the GUIs start at all, and both are
  handled by the launcher: Ansys ships only the `xcb` Qt platform plugin (a
  host `QT_QPA_PLATFORM=wayland` otherwise aborts every Qt product), and its Qt
  plugins live under `tp/qt/<ver>/linx64/bin/archdatadir/plugins`, outside the
  layout Qt searches, so `QT_QPA_PLATFORM_PLUGIN_PATH` has to point there. The
  runtime root also provides `/bin/csh` (several products ship `#!/bin/csh`
  helpers) and `libudev.so.0`, which the launchers need without help from
  `LD_LIBRARY_PATH` because they rebuild that variable themselves.

  One glibc compatibility knob is set for the same reason: Ansys' MainWin COM
  runtime (`commonfiles/MainWin/linx64/mw/.../libkernel32.so`) carries an
  executable-stack flag, and glibc 2.41+ refuses to `dlopen` such an object.
  The runtime therefore exports `GLIBC_TUNABLES=glibc.rtld.execstack=2` (only
  when the user has not set it).  Without it, Fluent Meshing's CAD/STEP import
  dies with `AnsCoInitialize() failed` and Workbench's COM components fail the
  same way.  Verified both directions: the field mesher reaches
  `creating FMComponent instance` with the tunable set, and reproduces the
  failure as soon as it is unset.

  Licensing is left entirely to the runtime environment
  (`ANSYSLMD_LICENSE_FILE`, `ANSYSLI_SERVERS`, `ANSYSLIC_DIR`); no licence
  file is shipped or written. See `packages/ansys/default.nix`.

- `arke`: Arke file manager from [arke-packages](https://github.com/Koimsurai/arke-packages),
  following this flake's `nixpkgs`. The lock pins 0.15.0-rc.1, the Linux preview
  selected by upstream's v0.15.1 installer (no Linux build on that stable tag).
  Run `nix run .#arke -- /path/to/folder`. The package adds Mesa Lavapipe as a
  Vulkan fallback for non-NixOS desktops. Verified `--version`, the desktop entry
  and a visible Wayland window with frame submissions under headless Sway.
- `comsol`: COMSOL Multiphysics 6.4.0.293 for Linux, unpacked from the
  installation DVD image and run in an FHS environment. The image is not
  redistributable, so the build needs it in the Nix store:
  `nix-store --add-fixed sha256 COMSOL_Multiphysics_6.4.0.293.iso` (a symlink
  is rejected; pass the real file). `packages/comsol/*.iso` is git-ignored, so a
  symlink to the image can sit there. It installs the core product, every
  module's data, English and Chinese documentation, the Application Library,
  the CAD import kernel and the Chatbot components. It leaves out the other
  platforms, the CUDA runtimes, COMSOL Server and the Windows-only LiveLink
  products. The result is about 19 GB. COMSOL reads its license from
  `$LMCOMSOL_LICENSE_FILE` (a file or `port@host`), else from
  `~/.config/comsol/license.dat`; the license is never stored in the repository.
  The environment bundles Mesa, so OpenGL (radeonsi, iris, llvmpipe) works
  without `nixGL`; NVIDIA GPUs are not covered. Mesa's OpenCL (rusticl) is
  enabled for `radeonsi` through `RUSTICL_ENABLE`, which you can override. If
  3D graphics still fail, `comsol -3drend sw` forces software rendering.
  `.#comsol.shell` opens a shell in the same environment for finding missing
  libraries. Help's embedded browser uses the bundled WebKitGTK; links and
  documents open in the host's default application through
  xdg-desktop-portal, which must be running on the host (non-web files such
  as PDFs may show an "Open With" chooser).
- `crommacode`: CrommaCode 1.0.41, the gamified desktop for coding agents,
  from the upstream Debian package. Both binaries stay in `opt/crommacode`:
  `cromma-bees`, the GPUI application that `bin/crommacode` wraps, and a second
  binary named `crommacode` beside it. wgpu renders through Vulkan with an
  EGL/GL fallback, so the wrapper points `XDG_DATA_DIRS`, `LIBGL_DRIVERS_PATH`
  and `__EGL_VENDOR_LIBRARY_DIRS` at Nix's mesa with `/run/opengl-driver` and
  `/usr/share` as fallbacks, and puts `curl` (update manifest) and `xdg-open`
  on `PATH`. The coding CLIs it launches (`claude`, `codex`, `git`, `gh`,
  `node`, ...) still come from the user's own environment. The desktop entry
  registers the `crommacode://` scheme.
  Verified: `nix build .#crommacode`, `crommacode --version` reporting 1.0.41,
  and a `CrommaCode` window with `WM_CLASS = "ai.cromma.bees"` under Xvfb,
  rendering through Vulkan/llvmpipe. Not verified: a hardware GPU, the in-app
  terminals, the session bridge with a real coding CLI, and the update check.
- `damask`: DAMASK solvers and Python tools, built from the upstream 3.1.0 source.
- `eta-desktop`: Eta Desktop 0.2.1-rc.1 from the upstream Linux x86_64 tarball.
  Run with `nix run .#eta-desktop`. The package installs the `eta://` desktop
  handler, icon and AppStream metadata. The NSH bootstrap prefers an existing
  `eta-host`; a private Nix-patched 0.6.1-rc.1 host from the same upstream
  commit is last on the host search path, avoiding a first-run download of a
  binary that expects the standard Linux loader.

  Verified: `nix build .#eta-desktop`, an `Eta` window (`dev.eta.client`) under
  Xvfb with an isolated home, and a separate `eta-bootstrap` launch using the
  bundled host (`eta-host running --connection` matched and HTTP returned 200).
  Not verified: live agent sessions or opening `eta://` links from a browser.
- `fastfetch`: nixpkgs' fastfetch without sqlite, so that a distro-packaged Nix's
  `nix-store` can still run under the wrapper's `LD_LIBRARY_PATH` and nix packages are
  counted. rpm and soar packages are not counted. Its version follows the locked
  nixpkgs; upgrade it with `nix flake update nixpkgs` here.
- `llama-cpp`: nixpkgs' llama.cpp built with CUDA for compute capability 7.5
  (Turing). It follows the version in the locked nixpkgs. To target another GPU,
  change `cudaCapabilities` in `flake.nix`. The programs are wrapped to find the
  WSL NVIDIA driver in `/usr/lib/wsl/lib`, since non-NixOS hosts have no
  `/run/opengl-driver/lib`.
- `maka`: Apache Maka built from the `rust-preview` branch (pinned commit), for
  WSL. It installs `maka` and `maka-python-worker` (which must sit beside it) and
  is built without the `native-desktop` feature, as upstream does for WSL.
  Computer Use then drives the Windows desktop through a matching Windows
  `maka.exe`; set `MAKA_CUA_WINDOWS_EXECUTABLE` to its WSL path at run time.
  The desktop shell and the Windows-only `maka-service` entry are not built.
  Maka's own V8 build is downloaded from its GitHub release, pinned by hash.
  The npm dependencies are fetched through `registry.yarnpkg.com`, which serves
  the same registry as `registry.npmjs.org` (reachable where the latter is
  not), and fixed-output builds trust the host CA bundle in
  `/etc/ssl/certs/ca-certificates.crt` for networks that re-sign HTTPS.
- `see`: See 0.4.5, a native code reader written in Go with MyGo, from the
  upstream Debian package. The binary dlopens GTK4, WebKitGTK 6.0,
  gtk4-layer-shell, GStreamer, libsecret, libsoup, X11 and Vulkan, so those Nix
  libraries go into its RUNPATH instead of `LD_LIBRARY_PATH` (which would leak
  into the shells and host tools the app spawns). `wrapGAppsHook4` supplies GIO
  modules (including `glib-networking`), gdk-pixbuf loaders, GSettings schemas
  and the GStreamer plugin path; the wrapper points Mesa, DRI, EGL and Vulkan at
  Nix's Mesa with `/run/opengl-driver` and `/usr/share` as fallbacks, and puts
  `ripgrep` and `xdg-open` on `PATH`. The upstream `opt/see` directory stays
  intact so the app still finds its icons and `libghostty-vt.so`. The build uses
  `patchelfUnstable` because nixpkgs' default patchelf 0.15.2 moves `.dynamic`
  into the read-only segment of this Go binary when adding a RUNPATH, which
  crashes the loader at startup.
  Verified: `nix build .#see`, `see --help`, and `see -n -w` under Xvfb with an
  isolated `HOME`/`XDG_*`, creating the "欢迎使用 See" welcome window and a
  workspace window with `WM_CLASS = "see"`, and initializing Vulkan through
  Nix's Mesa radv. Not verified: the embedded terminal (which loads
  `libghostty-vt.so` on demand), WebKit previews, GitHub PR features, and a
  real hardware GPU.
- `sip`: Sip 0.5.5, a Rust + Native Shell (NSH 0.10) desktop reader for RSS,
  podcasts, videos, social feeds and ebooks, from the upstream Linux x86_64
  tarball. The binary stays in `opt/sip` beside its `nsh/` resources; the
  wrapper adds `xdg-open`, WebKitGTK 6.0, GStreamer and GIO/GSettings data
  through `wrapGAppsHook4`, and points Mesa's DRI, EGL and Vulkan paths at Nix
  with `/run/opengl-driver` and host paths as fallbacks. The desktop entry,
  hicolor icon and AppStream metainfo are installed under `share/`. Global
  shortcuts go through `xdg-desktop-portal`; on Sway, where neither the wlr nor
  gtk backend implements `GlobalShortcuts`, `xdg-desktop-portal-gpui` supplies
  it.

  Verified: `nix build .#sip`; a cold start from an unrelated working
  directory in an isolated `HOME`/`XDG_*` under `xvfb-run` +
  `dbus-run-session`, showing the 1380x860 "Sip · 细品" window with
  `WM_CLASS = "ai.qiaomu.sip", "ai.qiaomu.sip"` and a populated feed and
  bilingual reading pane; `mcp-server.json` appearing in `$SIP_DATA_DIR` and
  both `/api/clip/handshake` and `/api/x-bookmarks/handshake` returning
  `ok`; Nix's GTK 4, GStreamer, Vulkan, Mesa EGL and Wayland libraries loading
  at runtime, with WebKitGTK and libsoup in the binary's `RUNPATH` and
  GStreamer, base, good, bad and libav plugins in the wrapper's GStreamer
  plugin path. On a real Sway session with the Nix profile in the portal's
  `XDG_DATA_DIRS` and `xdg-desktop-portal-gpui` preferred for
  `GlobalShortcuts`, portal startup and Sip's registration completed without
  warnings; the permission dialog saved `Ctrl+Alt+O` for `ai.qiaomu.sip`, and a
  restart re-registered it silently. Not verified: shortcut key activation,
  in-app WebKit browsing, media playback, and the AppImage artifact (the
  tarball is packaged). Several remote cover images failed to download in the
  isolated test.
- `voxtype`: nixpkgs' Voxtype with ONNX support and a PipeWire ALSA plugin path.
- `watt-toolkit`: Watt Toolkit (formerly Steam++) 3.3.0, from the upstream
  NativeAOT Linux tarball. The AOT build is a self-contained executable plus an
  `Accelerator` sub-process; the managed build, which ships its own .NET
  runtime under `dotnet/`, is not used. State goes to the standard XDG
  locations only (`$XDG_DATA_HOME/Steam++`, `$XDG_CACHE_HOME/Steam++`), so the
  store directory stays read-only. The wrapper puts `certutil` (`nss.tools`)
  and `xdg-open` (`xdg-utils`) on `PATH`, and points Mesa's GBM, DRI and EGL
  vendor paths at the Nix drivers with `/run/opengl-driver` as a fallback, so
  the GLX/EGL renderer comes from the store rather than the host. File dialogs
  go through the host's `xdg-desktop-portal` over D-Bus and fall back to the
  in-app chooser when the portal is absent, so no GTK is bundled.

  Host-side permissions are left to the host, as upstream intends: network
  acceleration rewrites `/etc/hosts` or the system proxy (the latter shells out
  to the host's `gsettings`), certificates are installed by re-running
  `Steam++.sh` through `pkexec` (which also needs `update-ca-trust`, `trust`
  or `certutil` against `~/.pki/nssdb` on the host), and the 80/443 listener
  needs `cap_net_bind_service` or `net.ipv4.ip_unprivileged_port_start=80`.

  Verified: `nix build .#watt-toolkit`; three cold starts in an isolated
  `HOME`/`XDG_*`, each creating the "Watt Toolkit" window with
  `WM_CLASS = "Steam++", "Steam++"` and loading Nix's `libEGL_mesa`,
  `libgallium` and `/dev/dri/renderD128`; `script/environment_check.sh -c`
  returning 200 with the wrapper's `PATH`; and the `Accelerator` binary running
  up to its own argument validation. Not verified: the acceleration itself
  (`hosts`, system proxy, PAC), certificate installation, Steam login and
  authenticator flows, the tray icon, in-app dialogs, and window creation in a
  plain X11 session (the window was seen under XWayland).

The flake currently supports `x86_64-linux`.

## Arke on NixOS

With this flake as `inputs.nix-packages`, import the upstream module in your
NixOS configuration. It uses the upstream package without the Lavapipe wrapper.

```nix
{
  imports = [ inputs.nix-packages.nixosModules.arke ];
  programs.arke.enable = true;
  # Optional: system-wide file indexing as root, disabled by default.
  # programs.arke.searchService.enable = true;
}
```

Update the pinned Arke input with `nix flake update arke-packages`. Desktop
associations and compositor shortcuts are left to the user.

## Overlay

`overlays.default` replaces nixpkgs' `voxtype` with a build that enables its
ONNX-backed engines and links `onnxruntime`. Apply it from a consuming flake
with `nixpkgs.overlays = [ inputs.<flake-name>.overlays.default ];`.

The `.#voxtype` package output additionally sets the PipeWire ALSA plugin path
for non-NixOS hosts.

## Build

```sh
nix build .#ansys2026r1
nix build .#arke
nix build .#comsol
nix build .#crommacode
nix build .#damask
nix build .#eta-desktop
nix build .#fastfetch
nix build .#llama-cpp
nix build .#maka
nix build .#see
nix build .#sip
nix build .#voxtype
nix build .#watt-toolkit
```

## Inputs and source integrity

- `flake.lock` pins the nixpkgs input. Review lock-file changes when updating it
  with `nix flake update nixpkgs`.
- Upstream source archives use fixed SHA-256 hashes in their package
  definitions. A matching hash verifies the fetched bytes; it does not certify
  the upstream source as safe.
- Packages reuse nixpkgs dependencies where practical. Keep credentials and
  machine-specific configuration out of this repository.
