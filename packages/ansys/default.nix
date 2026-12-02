{
  lib,
  stdenvNoCC,
  requireFile,
  buildFHSEnv,
  writeShellScript,
  writeShellScriptBin,
  symlinkJoin,
  python3,
  libarchive,
  udev,
  tcsh,
  glib,
  xprop,
  products ? [ "fluent" "mechapdl" "icemcfd" "parasolid" ],
  includeHelp ? true,
}:

let
  version = "2026R1";
  revision = "v261";

  # The media is 13 ISOs (~98 GiB) holding 373 `.TGZ`/`.GZ` payload archives.
  # DISK1 also carries the installer (`INSTALL`, `instcore/`), the product
  # manifests and the docs; every disc carries a `261-N.dvd` marker.
  #
  # These are the hashes of the media exactly as shipped.  No licence file and
  # no `_SolidSQUAD_` payload is part of any derivation here, and none is read:
  # licensing is left to the standard runtime variables (ANSYSLMD_LICENSE_FILE,
  # ANSYSLI_SERVERS, ANSYSLIC_DIR) that the user supplies.
  isos = {
    "1" = "sha256-d0exhWI/ZwCQdwTApjELKrDJZCfZBZnpMIaXnZ/A2y0=";
    "2" = "sha256-V11yG6At9Kp/fWmks+5O3ffE/c04cQFKd6jFvajzTkE=";
    "3" = "sha256-3T9F2S9u/aFUYMGHJ3nP9FuXsqf8Z4Nh+49sCwWZhZM=";
    "4" = "sha256-rY4MRqBCHb4bpurmytYw/tA9Anrr7l3RDiKLQZpryQw=";
    "5" = "sha256-kmwQIMTUryO82CYIvnLa+63iumgRDZ6vjIjAsuzt4qo=";
    "6" = "sha256-clW6QE3u0x6m5MZiyaIQ1jWPtI+shCEqxeF90C4TDLM=";
    "7" = "sha256-T6kX75OI87fs8hoIA51Kor5CRKj07GekCPByQ+OlH5o=";
    "8" = "sha256-baJ3JdnHc2D5NHR2WtBe/FsYVKBURj5atgpOczszGzU=";
    "9" = "sha256-N9eAOL+ycvN9CAwMyuia5Nc7CiGPus2DvCDUh0IUBDo=";
    "10" = "sha256-v4J1gOTqPc71UjOPuoUTFX3UFi7hl9rc9NOnmnVLPbg=";
    "11" = "sha256-tCuMtRnJVWx+/g85WgkYG1AOaJUr4VSquVZFNza59tk=";
    "12" = "sha256-O1DIaudmluHJn0qucu3/hCDovMc0GGeMW6vSElnVIys=";
    "13" = "sha256-3S3E4f1KCKetBwBJH+LQ0iRr8M2PGbQlCfY1e/TOsSs=";
  };

  media = lib.mapAttrs (n: hash:
    requireFile {
      name = "ANSYS2026R1_LINX64_DISK${n}.iso";
      inherit hash;
      message = ''
        Ansys installation media is not redistributable. Add the original
        image to the Nix store with:

          nix-store --add-fixed sha256 /path/to/ANSYS2026R1_LINX64_DISK${n}.iso
      '';
    }
  ) isos;

  # Disc number -> ISO path, as JSON for the stager.
  isosJson = builtins.toJSON (lib.mapAttrs (_: v: "${v}") media);

  # The 58 `cmdswitch` values that appear in `manifest/linx64/*.xml`, which is
  # what `INSTALL` actually accepts.  These are the manifest's own names and
  # differ from the flags printed by `INSTALL -help` in a few places
  # (`mechapdl` and `mapdl` are distinct, and there is no `acp`/`ansys`/`icepak`:
  # ACP ships inside `additive`, Mechanical Products is `ansyscust`-adjacent
  # geometry plus `mapdl`, and Icepak is a Fluent add-on).  Readers and plugins
  # (`*_reader`, `*_plugin`) are alternate install names for the same CAD
  # interface, so they are not listed.
  knownProducts = [
    "acad" "acis" "additive" "adinventor" "adr" "ansyscust" "aqwa" "autodyn"
    "avxsensors" "avxsensorscarmaker" "blademodeler" "catia4" "catia5" "catia6"
    "cfdpost" "cfx" "chemkin" "discoverysolverservices"
    "electromagneticsrsm" "electromagneticssuite" "ensight" "fensapice" "fluent"
    "forte" "geometryservice" "icemcfd" "jtopen" "lsdyna" "lumerical"
    "lumericalrpm" "lumericalveriloga" "mapdl" "mcre" "mechapdl" "mfl" "motion"
    "optislang" "optislang_ai" "optislang_core" "optislang_saf" "parasolid"
    "perceiveem" "polyflow" "proe" "rbfmorph" "reactionwb" "rocky" "rsm"
    "scadeone" "sherlock" "solidedge" "solidworks" "speoshpc" "speosrpc"
    "turbogrid" "twinai" "ug" "vssim"
  ];

  installAll = builtins.elem "all" products;

  selected = if installAll then [ ] else products;

  unknown = builtins.filter (p: !(builtins.elem p knownProducts)) selected;

  # "all" already implies the full set, so combining it with explicit names is
  # ambiguous; and an empty selection would hand the installer an empty product
  # file, which it silently treats as "install everything".
  validatedProducts =
    assert lib.assertMsg (products != [ ])
      "ansys2026r1 needs at least one product; use products = [ \"fluent\" ] or products = [ \"all\" ]";
    assert lib.assertMsg (!(installAll && builtins.length products > 1))
      "\"all\" already selects every product, so it cannot be combined with other entries in products";
    assert lib.assertMsg (unknown == [ ])
      "unknown Ansys product(s): ${lib.concatStringsSep " " unknown}. Known: ${lib.concatStringsSep " " knownProducts}";
    products;

  # `-productfile` takes bare names, one per line, without the leading dash.
  # Derived from `validatedProducts` so the assertions above are evaluated even
  # for `products = [ "all" ]`, where no product file is actually written.
  productFile = lib.concatMapStrings (p: p + "\n") validatedProducts;

  selectionLabel = if installAll then "all" else lib.concatStringsSep ", " selected;

  # Landmark files, keyed by product, that must exist once a selection has been
  # installed.  `ansys261` only appears with Mechanical APDL / the Mechanical
  # Workbench core, so a Fluent- or Lumerical-only build must not be checked
  # for it.  Products without a stable landmark fall back to the general
  # "Installation Complete" + non-empty tree check.
  # Only paths that are stable across releases are listed; a product without an
  # entry falls back to the general "Installation Complete" + non-empty tree
  # check, which is why `parasolid` (a CAD import kernel that installs into
  # `cads/` with no launcher of its own) needs no entry.
  landmarks = {
    mechapdl = "${revision}/ansys/bin/ansys261";
    mapdl = "${revision}/ansys/bin/ansys261";
    fluent = "${revision}/fluent/bin/fluent";
    cfx = "${revision}/CFX/bin/cfx5";
    cfdpost = "${revision}/CFD-Post/bin/cfdpost";
    icemcfd = "${revision}/icemcfd/linux64_amd/icemcfd";
    turbogrid = "${revision}/TurboGrid/bin/cfxtg";
    electromagneticssuite = "${revision}/Electronics/Linux64";
    additive = "${revision}/ACP/ACP.sh";
  };

  # Which landmarks apply: every selected product that has one, and for "all"
  # the Mechanical APDL tree (which is always part of a full install).
  requiredLandmarks =
    let
      chosen = if installAll then [ "mechapdl" ] else selected;
    in
    map (p: landmarks.${p}) (builtins.filter (p: builtins.hasAttr p landmarks) chosen);

  landmarkChecks = lib.concatMapStrings (path: ''
    if [ ! -e "$out/${path}" ]; then
      echo "expected ${path} in the installation but it is missing:" >&2
      tail -60 $TMPDIR/install.log >&2
      exit 1
    fi
  '') requiredLandmarks;

  # Workbench's "Open web app" and HPS project links go through
  # `Ansys.Utilities.FileSystem::launchBrowserOnLinux`.  Its IL is a chain of
  # three attempts:
  #
  #   1. Process.Start(new ProcessStartInfo(url) {            // url as program
  #        EnvironmentVariables["LD_LIBRARY_PATH"] = "" })
  #   2. Process.Start(new ProcessStartInfo("xdg-open") {     // UseShellExecute
  #        UseShellExecute = false,                          // = false, so the
  #        Arguments = "\"" + url + "\"" })                  // env var is legal
  #   3. Process.Start(new ProcessStartInfo("firefox") { ... })
  #
  # Branch 1 is the one that throws the reported InvalidOperationException: it
  # touches `EnvironmentVariables` while `UseShellExecute` still has its default
  # of `true`, which Mono refuses outright.  The exception is caught and the
  # chain moves on, so branches 2 and 3 are the actual fallbacks -- and both
  # need `xdg-open`/`firefox` on `PATH` *inside* the FHS root.  `buildFHSEnv`
  # does not provide them: it keeps the host's PATH (which has no
  # `xdg-open`/`firefox` here) and the rootfs ships no `/usr/bin/xdg-open`.
  #
  # Supplying `xdg-open` is therefore the whole fix.  Hand the URL to the host's
  # default application through the desktop portal, the same way the COMSOL
  # package does: the FHS root has no browsers or `.desktop` files of its own,
  # and Ansys' launchers prepend their own library directories, which must not
  # leak into anything `gio` starts.
  xdgOpenPortal = writeShellScriptBin "xdg-open" ''
    unset LD_PRELOAD LD_LIBRARY_PATH
    GIO_USE_PORTALS=1 exec ${lib.getExe' glib "gio"} open "$@"
  '';

  # Two separate FHS roots, deliberately:
  #
  #   installerEnv  runs `INSTALL` during the build and is a *build input* of
  #                 the 30 GiB derivation, so it must stay frozen -- anything
  #                 added here forces a full reinstall.
  #   runtimeEnv    is what the shipped launcher enters, so it is free to grow
  #                 as products turn out to need more libraries.
  #
  # Ansys bundles its own Qt, MKL and mono in both cases, so neither root needs
  # more than the installer's prerequisite list and the X/Motif/OpenGL stack.
  mkFhsEnv =
    { name, runScript, extra ? _: [ ], profile ? null, extraBuildCommands ? "" }:
    buildFHSEnv ({
      inherit name runScript;
      targetPkgs = p: with p; [
        # POSIX sh plus the tar/gzip/awk the installer drives.
        bash coreutils findutils gnugrep gnused gawk which hostname procps util-linux
        ksh tcsh perl bc file
        # INSTALL's installerPrereqPackages list.
        zlib libxcrypt-legacy libuuid ncurses5 stdenv.cc.cc.lib curl openssl
        # Mechanical APDL links libXm.so.4 and libXp.so.6 directly; the rest of
        # the stack is dlopened by Qt.
        libGL libGLU mesa libx11 libxext libxrender libxtst libxi libxrandr libxcursor
        libxfixes libxcomposite libxdamage libxxf86vm libxcb libxkbcommon
        xcbutil xcbutilcursor xcbutilimage xcbutilkeysyms xcbutilrenderutil xcbutilwm
        xcbutilxrm fontconfig freetype glib glibc motif libxp libxt libxmu libxpm
        libsm libice libjpeg_turbo libpng libnsl libtirpc
        # Probed at runtime by the MPI bootstrap and the solver preflight.
        libpciaccess libnl rdma-core numactl sqlite
      ] ++ extra p;
    }
    # `buildFHSEnv` appends this to /etc/profile, which the FHS init script
    # sources before every entry point -- including `-c` invocations.  Passing
    # the attribute only when it is used keeps `installerEnv`'s derivation hash
    # unchanged, so tuning the runtime root never rebuilds the installation.
    // lib.optionalAttrs (profile != null) { inherit profile; }
    // lib.optionalAttrs (extraBuildCommands != "") { inherit extraBuildCommands; });

  installerEnv = mkFhsEnv {
    name = "ansys-installer";
    runScript = "bash";
  };

  # Chromium asks for `libudev.so.0`, the SONAME from before the systemd merge;
  # systemd now ships only `libudev.so.1`, which is ABI-compatible for the DRM
  # enumeration Qt performs.  The alias cannot live in the FHS `buildEnv` (a
  # second SONAME for an already-merged library is pruned), so the launcher
  # prepends this directory to LD_LIBRARY_PATH instead.
  udevCompat = stdenvNoCC.mkDerivation {
    pname = "libudev-soname-compat";
    version = "0";
    dontUnpack = true;
    buildCommand = ''
      mkdir -p $out/lib
      ln -s ${udev}/lib/libudev.so.1 $out/lib/libudev.so.0
    '';
  };

  # A `bin/csh` for the FHS `buildEnv` to merge.  Ansys ships `#!/bin/csh`
  # helper scripts in several products; the FHS root only provides tcsh, so this
  # name has to exist before any product script runs.
  cshCompat = stdenvNoCC.mkDerivation {
    pname = "csh-compat";
    version = "0";
    dontUnpack = true;
    buildCommand = ''
      mkdir -p $out/bin
      ln -s ${tcsh}/bin/tcsh $out/bin/csh
    '';
  };

  runtimeEnv = mkFhsEnv {
    name = "ansys-runtime";
    runScript = "bash";
    extra = p: with p; [
      # `ansys261`/`mapdl` refuse to start without `scp` on PATH; the solver
      # launchers also call `ssh`.  `xauth`/`xvfb-run` back the GUI wrappers.
      openssh xauth xvfb-run
      # Workbench's Qt WebEngine (libAns.QT.so) links NSS/NSPR for TLS and talks
      # to the session bus.
      nss nspr dbus
      # Fluent's Compiled UDF support shells out to the system C toolchain
      # (`gcc`/`ld`/`make`) from inside its own build directory, so the
      # compiler has to be a real one on PATH with a usable libc.
      gcc binutils gnumake glibc.dev
      # Fluent and CFD-Post link libtinfo through ncurses and expect the GLVND
      # entry points.  `libatomic.so.1` is not a package of its own; it comes
      # from the gcc runtime that the same list already provides.
      ncurses libglvnd
      # The gtk3 stack backs the file choosers in the CFD-Post/ICEM GUIs.
      gtk3
      # EnSight's Qt6 client links these directly for GPU/X11 enumeration.
      libdrm libxshmfence libXxf86vm libXScrnSaver
      alsa-lib libpulseaudio libxcomposite libxrandr libxtst
      expat libbsd libmd libxkbfile libxkbcommon libfontenc
      libXrender libXi libXcursor libXrandr libXtst libXinerama
      libwebp libtiff libjpeg_turbo
      # Fluent probes the GPU by running `glxinfo` at startup.  Without it the
      # probe fails and Fluent prints "graphics capability check failed,
      # hardware acceleration will be disabled" and falls back to software
      # rendering.  `xdpyinfo` is the companion probe for the X server itself.
      mesa-demos xdpyinfo
      # Codejock's DockingPane (`aisol/dll/linx64/libdockingpane.so`, the COM
      # control Workbench puts its panes in) links `libgdiplus.so.0` for its
      # GDI+ drawing.  `runwb2` puts Ansys' own mono lib directory on
      # `LD_LIBRARY_PATH`, so `libgdiplus.so.0` itself is found -- but that
      # copy is linked against cairo and zstd, and neither was reachable from
      # the FHS root.  `dlopen` of `libdockingpane.so` therefore failed at the
      # `libgdiplus.so.0` hop, which Workbench reports as
      # "Error while loading the DockingPane" the first time a geometry
      # editor is started.  `gtk3` is already here but does not pull cairo
      # into the rootfs (its own copy stays in its private closure), so list
      # the two libraries explicitly.  Verified in the built runtime root:
      # `ldd libgdiplus.so.0` went from "libcairo.so.2, libzstd.so.1 =>
      # not found" to resolving every object.
      cairo zstd
      # `/usr/bin/csh` (merged from this) satisfies the `#!/bin/csh` scripts.
      cshCompat
      # `libudev.so.0` must be visible to the loader itself, not only through
      # LD_LIBRARY_PATH: the Ansys launchers rebuild that variable from scratch,
      # which is what made the Workbench GUI abort at startup.
      udevCompat
      # Workbench's HPS "open web app" link runs `xdg-open` from inside the FHS
      # root (see `xdgOpenPortal` above); without it the launcher's whole
      # browser chain fails and the user sees the "[XWayland] Ansys Workbench"
      # popup instead of a browser tab.
      xdgOpenPortal
    ];
    # Every entry point -- the dispatcher, `ansys2026r1 shell`, and
    # `nix run .#ansys2026r1.shell` -- sources /etc/profile, so putting the
    # `libudev.so.0` alias here covers all of them instead of only the commands
    # that go through the launcher.
    profile = ''
      export LD_LIBRARY_PATH="${udevCompat}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

      # glibc 2.41+ refuses to `dlopen` a shared object whose `GNU_STACK`
      # segment is marked executable.  Ansys' MainWin COM runtime ships one:
      # `commonfiles/MainWin/linx64/mw/lib-amd64_linux_optimized/libkernel32.so`
      # has an RWE stack, so loading it fails with "cannot enable executable
      # stack as shared object requires: Invalid argument" and every MainWin
      # consumer dies -- Fluent Meshing's CAD/STEP import reports
      # "AnsCoInitialize() failed", and the Workbench COM components go with
      # it.  `execstack=2` makes the loader accept such objects (the stack is
      # *not* made executable; the flag is only tolerated) instead of failing.
      # The user's own value wins if they set one.
      export GLIBC_TUNABLES="''${GLIBC_TUNABLES:-glibc.rtld.execstack=2}"
    '';

    # `LD_LIBRARY_PATH` alone is not enough: the Ansys launchers rebuild it from
    # scratch (runwb2 does exactly that), which dropped `libudev.so.0` and made
    # the Workbench GUI abort on startup.  Put the alias in the rootfs `lib`
    # directory so the dynamic loader finds it without any help from the
    # environment.  `csh` is added the same way for scripts that need it before
    # the launcher is involved.
  };

  # `INSTALL` refuses to run its GUI-less path unless the temp directory can
  # execute a script; it also needs the docs beside it or exits 5.  Both are
  # handled by the stager, so the invocation itself only needs the flags.
  unwrapped = stdenvNoCC.mkDerivation {
    pname = "ansys-unwrapped";
    inherit version includeHelp;
    # Force the selection assertions for every branch, including `"all"`.
    validated = builtins.length validatedProducts;

    nativeBuildInputs = [ python3 libarchive installerEnv ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    # ~30 GiB of prebuilt binaries: no patching, no shebang rewriting, no
    # reference scanning.  Ansys resolves its own libraries through $ORIGIN.
    dontPatchELF = true;
    dontPatchShebangs = true;
    dontStrip = true;
    dontFixup = true;

    buildCommand = ''
      # The media is mastered read-only, and the installer copies those modes
      # into everything it writes, so removals need the write bit restored.
      purge() {
        [ -e "$1" ] || return 0
        chmod -R u+w "$1" 2>/dev/null || true
        rm -rf "$1"
      }

      media=$TMPDIR/media
      python3 ${./stage-media.py} skeleton \
        --isos ${lib.escapeShellArg isosJson} \
        --media "$media"

      ${lib.optionalString (!installAll) ''
        printf '%s' ${lib.escapeShellArg productFile} > $TMPDIR/products.txt
        selectionArgs="-productfile $TMPDIR/products.txt"
      ''}
      ${lib.optionalString installAll ''
        # No product flag and no product file means "install everything".
        selectionArgs=""
      ''}

      # --- Phase A: ask the installer which archives this selection needs ----
      #
      # The manifests cannot answer this: `manifest/linx64/mapdl.xml` lists 41
      # archives for Mechanical APDL where the installer actually unpacks 93
      # (Workbench core, mono, the Python runtimes, `tp/*` and friends come from
      # an internal dependency graph that the manifests do not describe).
      #
      # Run the installer once against the skeleton with no payload at all.
      # Every extraction fails instantly, but it still logs an `Extraction:`
      # line for each archive it intends to unpack, so that list is the exact
      # closure for this selection -- measured rather than guessed.
      echo "probing the product closure..." >&2
      set +e
      ( cd "$media" && ansys-installer -c "
          env -u DISPLAY ./INSTALL -silent -nochecks -fakesilent \
            -install_dir $TMPDIR/probe -usetempdir $TMPDIR/probe-tmp \
            $selectionArgs
        " ) > $TMPDIR/probe.log 2>&1
      set -e

      grep 'Extraction:' $TMPDIR/probe.log \
        | sed 's/.*Extraction: //; s/ \.\.\.$//' \
        | sed "s|$media/||" \
        | sort -u > $TMPDIR/wanted.txt

      if [ ! -s $TMPDIR/wanted.txt ]; then
        echo "the installer reported no archives to extract:" >&2
        tail -40 $TMPDIR/probe.log >&2
        exit 1
      fi
      echo "  closure: $(wc -l < $TMPDIR/wanted.txt) archives" >&2

      ${lib.optionalString (!includeHelp) ''
        # Drop the bundled help viewer and the product documentation archives.
        grep -vE '^hlp/' $TMPDIR/wanted.txt > $TMPDIR/wanted.tmp || true
        mv $TMPDIR/wanted.tmp $TMPDIR/wanted.txt
      ''}

      # --- Phase B: stage exactly those archives, then install for real ------
      python3 ${./stage-media.py} payload \
        --isos ${lib.escapeShellArg isosJson} \
        --media "$media" \
        --wanted $TMPDIR/wanted.txt

      purge $TMPDIR/probe
      purge $TMPDIR/probe-tmp

      # Install straight into the final store path so the absolute paths the
      # installer bakes into its launchers (menulist.ans, RSM's rsmlauncher,
      # arcmaster, arcnode) come out correct and the tree needs no rewriting.
      echo "running the installer..." >&2
      set +e
      ( cd "$media" && ansys-installer -c "
          env -u DISPLAY ./INSTALL -silent -nochecks -fakesilent \
            -install_dir $out -usetempdir $TMPDIR/inst-tmp \
            $selectionArgs
        " ) > $TMPDIR/install.log 2>&1
      set -e

      # A missing archive only produces a warning, so verify the payload landed.
      # The installer's own success line is the general check; per-product
      # landmark files catch a silently incomplete install.
      if ! grep -q 'Installation Complete' $TMPDIR/install.log; then
        echo "the installer did not report a completed installation:" >&2
        tail -60 $TMPDIR/install.log >&2
        exit 1
      fi
      if [ -z "$(ls -A "$out/${revision}" 2>/dev/null)" ]; then
        echo "the installer produced an empty ${revision} tree:" >&2
        tail -60 $TMPDIR/install.log >&2
        exit 1
      fi
      ${landmarkChecks}

      # The tree is mastered read-only, and the installer copies those modes
      # into everything it writes.  Restore the write bit before pruning.
      chmod -R u+w "$out" 2>/dev/null || true

      # The installer leaves logs, machine-specific state and a temp-dir
      # pointer inside the prefix; none of it belongs in the store path.
      rm -rf "$out/CADConfigLogs"
      rm -f "$out/install.log" "$out/install.err"
      rm -f "$out/${revision}/installer/installdirs.dat"
      rm -f "$out/${revision}/install.id"

      ${lib.optionalString (!includeHelp) ''
        rm -rf "$out/${revision}/commonfiles/help"
        rm -rf "$out/${revision}/ansys/docu"
      ''}

      # Anything still naming the build tree would break once the store path is
      # garbage-collected.  Third-party text mentions `/build` for reasons of
      # its own (jQuery URLs, numpy's `build_ext`), so match only the paths this
      # derivation actually created.  `ans_install_tmp` is *not* matched: it is
      # the installer's own default temp-dir template, hard-coded upstream.
      # Look for these as *absolute paths at a word boundary*.  A bare
      # `grep /build/media` also matches the image URL
      # `https://s3.amazonaws.com/www3.ensight.com/build/media/...` that ships
      # inside EnSight's Python metadata, which is not a leak.
      for leak in "$TMPDIR/media" "$TMPDIR/probe" "$TMPDIR/inst-tmp"; do
        hits=$(grep -rlE --binary-files=without-match "(^|[^[:alnum:]_./-])$leak(/|\$)" "$out" 2>/dev/null || true)
        if [ -n "$hits" ]; then
          echo "build path $leak leaked into the installation:" >&2
          echo "$hits" | head -20 >&2
          exit 1
        fi
      done
      if grep -rlE --binary-files=without-match "$TMPDIR/products\.txt" "$out" 2>/dev/null; then
        echo "the product file path leaked into the installation" >&2
        exit 1
      fi

      mkdir -p "$out/bin"
    '';

    meta = {
      description = "Ansys ${version} engineering simulation suite (${selectionLabel})";
      homepage = "https://www.ansys.com";
      license = lib.licenses.unfree;
      platforms = [ "x86_64-linux" ];
    };
  };

  # One entry point that dispatches to whichever products this build contains.
  # Each target is checked at runtime, so a single wrapper serves every
  # selection; a missing product prints how to rebuild with it.
  launcher = writeShellScript "ansys2026r1" ''
    set -eu
    root="${unwrapped}/${revision}"

    usage() {
      cat >&2 <<'EOF'
    usage: ansys2026r1 <command> [args...]

    commands:
      mapdl, ansys261   Mechanical APDL
      runwb2, wb        Ansys Workbench
      fluent            Fluent
      cfx5              CFX
      cfdpost           CFD-Post
      icemcfd           ICEM CFD
      turbogrid         TurboGrid
      ansysedt          Electronics Desktop
      acp               Ansys Composite PrepPost
      ensight           EnSight (installed with Fluent)
      list              Show which commands this build contains
      shell             Interactive shell in the runtime environment

    Licensing comes from the usual Ansys environment variables
    (ANSYSLMD_LICENSE_FILE, ANSYSLI_SERVERS, ANSYSLIC_DIR).
    EOF
    }

    # First existing candidate wins.  The release notes list one canonical path
    # per product, but the layout has moved between releases, so probe the
    # known alternatives instead of trusting a single location.
    pick() {
      for candidate in "$@"; do
        if [ -e "$candidate" ]; then echo "$candidate"; return 0; fi
      done
      # Fall back to the canonical path so the "not part of this build"
      # message can name a path that would have existed.
      echo "$1"
    }

    target_for() {
      case "$1" in
        mapdl|ansys261) echo "$root/ansys/bin/ansys261" ;;
        runwb2|wb)      echo "$root/Framework/bin/Linux64/runwb2" ;;
        fluent)         echo "$root/fluent/bin/fluent" ;;
        cfx5)           echo "$root/CFX/bin/cfx5" ;;
        cfdpost)        pick "$root/CFD-Post/bin/cfdpost" "$root/CFDPost/bin/cfdpost" \
                             "$root/cfdpost/bin/cfdpost" "$root/cfdpost" ;;
        icemcfd)        pick "$root/icemcfd/linux64_amd/bin/icemcfd" \
                             "$root/icemcfd/bin/icemcfd" "$root/icemcfd/icemcfd" ;;
        turbogrid)      echo "$root/TurboGrid/bin/cfxtg" ;;
        ensight)        pick "$root/CEI/bin/ensight261" "$root/CEI/bin/ensight" ;;
        ansysedt)       echo "$root/Electronics/Linux64/ansysedt" ;;
        acp)            echo "$root/ACP/ACP.sh" ;;
        *)              return 1 ;;
      esac
    }

    cmd=''${1:-}
    [ -n "$cmd" ] || { usage; exit 2; }
    shift

    # The Ansys launchers look these up, and every product's own scripts
    # assume them; set them once here unless the caller already did.
    export AWP_ROOT261="''${AWP_ROOT261:-$root}"
    export ANSYS_INSTALLED="''${ANSYS_INSTALLED:-${unwrapped}}"

    case "$cmd" in
      -h|--help|help) usage; exit 0 ;;
      shell)
        # Hand the remaining arguments to the runtime shell, so
        # `ansys2026r1 shell -c 'echo $AWP_ROOT261'` behaves like bash -c.
        exec ${runtimeEnv}/bin/ansys-runtime "$@"
        ;;
      list)
        for c in mapdl runwb2 fluent cfx5 cfdpost icemcfd turbogrid ansysedt acp ensight; do
          printf '%-10s' "$c"
          if [ -e "$(target_for "$c")" ]; then echo "present"; else echo "missing"; fi
        done
        exit 0
        ;;
    esac

    target=$(target_for "$cmd") || { echo "unknown command: $cmd" >&2; usage; exit 2; }

    # The GUI products need an X display; Ansys ships only the xcb platform
    # plugin, so without one Qt aborts inside mono and the user sees a native
    # crash dump instead of the real cause.  Pure CLI invocations are passed
    # through, because `-help`, `-version` and batch flags are useful without a
    # display and would otherwise be blocked here.
    gui_cmd=0
    case "$cmd" in
      runwb2|wb|cfdpost|icemcfd|turbogrid|ansysedt|acp|ensight) gui_cmd=1 ;;
    esac
    if [ "$gui_cmd" = 1 ] && [ -z "''${DISPLAY:-}" ]; then
      for arg in "$@"; do
        case "$arg" in
          -h|-help|--help|-version|--version|-batch|-nogui|-g|-help=*)
            gui_cmd=0 ;;
        esac
      done
      if [ "$gui_cmd" = 1 ]; then
        echo "ansys2026r1: $cmd needs an X display but DISPLAY is unset" >&2
        echo "run it from a desktop session, or wrap it in xvfb-run" >&2
        exit 1
      fi
    fi

    if [ ! -e "$target" ]; then
      echo "ansys2026r1: '$cmd' is not part of this build" >&2
      echo "rebuild with products = [ ... \"$cmd\" ... ], or products = [ \"all\" ]" >&2
      exit 1
    fi

    # Do not leak host state into the FHS root.  The Qt/GTK platform variables
    # are the ones that actually break the bundled Qt: this host sets
    # `QT_QPA_PLATFORM=wayland`, and Ansys ships only the xcb plugin, so every
    # Qt product aborted with "no Qt platform plugin could be initialized".
    unset LD_PRELOAD QT_QPA_PLATFORM QT_QPA_PLATFORM_PLUGIN_PATH QT_PLUGIN_PATH \
          QT_IM_MODULE QT_IM_MODULES GDK_BACKEND GTK_THEME

    # --- MainWin must not create override-redirect top levels ------------
    # MainWin (the Motif-based toolkit behind DesignModeler, Mechanical APDL
    # and the dialogs Workbench hands them) decides at `MwX11Init` time whether
    # a compositor may manage its top-level windows at all.  `MwIsWMRunning`
    # only counts a WM as running when it advertises an ICCCM identity it
    # recognises, and sway/XWayland advertises none: it sets only
    # `_NET_SUPPORTING_WM_CHECK` and the window behind it carries no name.
    # `MwGetIcccmWM` therefore returns 9 ("no WM"), the whole
    # `bWMManaged`/`bReparentingWM`/`bZorderManagedByWM` block is skipped, and
    # every top level is then created with `CWOverrideRedirect` set:
    #
    #   MwCreateXWindow: `test %r13d,%r13d; je ...` -> `or $0x2,%ah`
    #
    # The result is a window that is invisible to sway (no tiling, no
    # workspace switch, no Waybar entry) and floats above every other window,
    # which is exactly how DesignModeler ended up pinned over the whole
    # desktop.  `MWWM` overrides that detection: any non-empty value makes
    # MainWin treat the display as WM-managed regardless of what the WM
    # advertises.  `ALLWM` is the value Ansys documents for "manage every
    # top level", so a real compositor decorates, tiles and can move the
    # window; verified on a headless sway, where the same MainWin top level
    # went from `Override Redirect State: yes` to `no` and started obeying
    # `swaymsg resize`.  Popup/override windows (menus, tooltips) keep their
    # own override-redirect flag, so only real top levels change.
    export MWWM="''${MWWM:-ALLWM}"

    # Ansys keeps its Qt plugins outside the layout Qt would guess (they live
    # under `tp/qt/<ver>/linx64/bin/archdatadir/plugins`), and every product
    # bundles its own Qt copy, so point each one at its own directory.  Without
    # this Qt fails to create the platform integration even with DISPLAY set.
    for qt in "$root"/tp/qt/*/linx64; do
      [ -d "$qt/bin/archdatadir/plugins" ] || continue
      export QT_QPA_PLATFORM_PLUGIN_PATH="$qt/bin/archdatadir/plugins/platforms''${QT_QPA_PLATFORM_PLUGIN_PATH:+:$QT_QPA_PLATFORM_PLUGIN_PATH}"
      export QT_PLUGIN_PATH="$qt/bin/archdatadir/plugins''${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
    done
    # Ansys only ships the xcb backend; force it whenever a display exists so a
    # host Wayland session cannot select a plugin that is not there.
    if [ -n "''${DISPLAY:-}" ]; then
      export QT_QPA_PLATFORM=xcb
    fi

    # --- HiDPI on a scaled Wayland output --------------------------------
    # wlroots-lily's XWayland runs at the panel's *native* resolution: on a
    # `scale 2` output `xdpyinfo` reports 3840x2160 while the compositor lays
    # the same surface out as 1920x1080.  Nothing upscales the X11 clients, so
    # every Ansys window drew at 1x and the compositor then downsampled it by
    # two -- half-sized text, soft edges.
    #
    # The X server publishes the factor it was started with in the
    # `_XWAYLAND_GLOBAL_OUTPUT_SCALE` root property (the same one sway's
    # `30-xwayland.conf` sets), so read it instead of guessing from DPI.  A
    # plain 1x Xorg session has no such property and is left untouched.
    #
    # `xprop` is called through its store path: the runtime shell is an FHS
    # root whose `PATH` is the host's, so relying on a host `xprop` would make
    # the scaling silently depend on what happens to be installed outside.
    ansys_x_scale=""
    if [ -n "''${DISPLAY:-}" ]; then
      ansys_x_scale=$(
        ${xprop}/bin/xprop -root _XWAYLAND_GLOBAL_OUTPUT_SCALE 2>/dev/null |
          sed -n 's/.*=[[:space:]]*//p' | tr -cd '0-9.'
      )
    fi
    case "$ansys_x_scale" in
      "" | 0 | 0.0 | 1 | 1.0) ;;
      *)
        # Qt (Workbench's embedded toolkit, Fluent, CFD-Post, ...): raise the
        # device pixel ratio *and* pin the logical DPI to 96.
        #
        # `QT_AUTO_SCREEN_SCALE_FACTOR=1` alone would work here, but only
        # because the session happens to set `Xft.dpi: 192`; pairing a scale
        # factor with that DPI is what scales the fonts twice.  Measured with
        # the bundled Qt 5.15.19 against the live :0, at Xft.dpi 192:
        #   QT_SCALE_FACTOR=2                -> font height 58 px (double)
        #   QT_SCALE_FACTOR=2 QT_FONT_DPI=96 -> font height 30 px (correct),
        #   dpr 2, logical geometry 1920x1080.
        #
        # Every value is a `:-` default so a per-invocation override (or a
        # session that wants a different font DPI) still wins, matching the
        # `GLIBC_TUNABLES`/`AWP_ROOT261` style used elsewhere in this file.
        export QT_SCALE_FACTOR="''${QT_SCALE_FACTOR:-$ansys_x_scale}"
        export QT_FONT_DPI="''${QT_FONT_DPI:-96}"
        # MainWin (DesignModeler, Mechanical APDL, the dialogs Workbench hands
        # it) has no window scaling of its own, but multiplies the font heights
        # it looks up by `MWFONT_SCALE_FACTOR` and its dialog unit metrics by
        # `MWDLG_FACTOR_X`/`MWDLG_FACTOR_Y`; all three are doubles defaulting
        # to 1 (`MwFontInit`, `MwAdjustCharDimensions` in libgdiuser32.so).
        export MWFONT_SCALE_FACTOR="''${MWFONT_SCALE_FACTOR:-$ansys_x_scale}"
        export MWDLG_FACTOR_X="''${MWDLG_FACTOR_X:-$ansys_x_scale}"
        export MWDLG_FACTOR_Y="''${MWDLG_FACTOR_Y:-$ansys_x_scale}"
        ;;
    esac

    # The runtime shell's /etc/profile already puts `libudev.so.0` on
    # LD_LIBRARY_PATH, so only two things are left: hand the script to the
    # interpreter its shebang names when that interpreter lives at a path the
    # FHS root does not have, and otherwise exec it directly.
    #
    # ICEM CFD's `global_gui`/`global` start with `#!/bin/csh -f`; the FHS root
    # ships tcsh as /bin/tcsh only, and /bin cannot be extended because it is
    # mounted read-only.  Running `tcsh <script>` is equivalent and avoids
    # needing csh at all.
    exec ${runtimeEnv}/bin/ansys-runtime -c '
      target="$1"; shift
      case "$(head -c 64 "$target" 2>/dev/null | head -1)" in
        *"/csh "*) exec ${tcsh}/bin/tcsh "$target" "$@" ;;
      esac
      exec "$target" "$@"
    ' ansys "$target" "$@"
  '';
in
# The dispatcher lives in a thin `symlinkJoin` on top of the installed tree:
# layering it with `overrideAttrs` would re-run the 27-minute installation to
# produce a second identical 30 GiB store path.
symlinkJoin {
  name = "ansys2026r1-${version}";
  inherit version;
  paths = [ unwrapped ];

  postBuild = ''
    mkdir -p $out/bin $out/share/applications
    ln -sf ${launcher} $out/bin/ansys2026r1

    root=${unwrapped}/${revision}

    # Icons Ansys ships.  Several products have no launcher-sized icon of their
    # own (Fluent and ICEM CFD keep only in-window bitmaps), so those fall back
    # to the Ansys mark rather than shipping a filename that does not resolve.
    generic_icon=$root/Images/WB_32x32.png

    # install_icon <source> <name> -- copy a PNG into the hicolor bucket that
    # matches its real width, then echo the icon name.  Ansys ships launcher
    # art anywhere from 32x32 to 800x480, so declaring one fixed size would be
    # wrong (desktop environments would scale from a mislabelled bitmap).
    install_icon() {
      if [ -f "$1" ]; then
        w=$(file "$1" | sed -n 's/.*PNG image data, \([0-9]\+\) x .*/\1/p')
        # Anything that is not a plain number (missing file, odd format) is
        # treated as 256 so the icon still lands somewhere sensible.
        printf '%s' "$w" | grep -qxE '[0-9]+' || w=256
        for bucket in 16 22 24 32 48 64 128 256 512; do
          [ "$w" -le "$bucket" ] && { w=$bucket; break; }
        done
        [ "$w" -gt 512 ] && w=512
        bucket="$w""x""$w"
        mkdir -p "$out/share/icons/hicolor/$bucket/apps"
        cp "$1" "$out/share/icons/hicolor/$bucket/apps/$2.png"
        echo "$2"
      else
        echo generic
      fi
    }

    # Any product can be absent: the selection is whatever `products` was.
    install_icon "$generic_icon" ansys-generic > /dev/null

    # desktop <file> <Name> <Comment> <Exec...> <icon>
    desktop() {
      file=$1; name=$2; comment=$3; shift 3
      printf '%s\n' \
        '[Desktop Entry]' \
        'Type=Application' \
        "Name=$name" \
        "Comment=$comment" \
        "Exec=$out/bin/ansys2026r1 $*" \
        "Icon=$icon" \
        'Categories=Education;Science;Engineering;' \
        'Terminal=false' \
        'StartupNotify=true' > "$out/share/applications/$file"
    }

    # Mechanical APDL only has a GUI worth launching with -g.
    if [ -x "$root/ansys/bin/ansys261" ]; then
      icon=$(install_icon "$root/ansys/gui/en-us/images/ansysLogo32x32.png" ansys-mapdl)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-mapdl.desktop "Ansys Mechanical APDL 2026 R1" \
        "Finite element analysis" 'mapdl -g'
    fi

    if [ -x "$root/Framework/bin/Linux64/runwb2" ]; then
      icon=$(install_icon "$root/commonfiles/CFX/etc/icons/wb_logo.png" ansys-workbench)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-workbench.desktop "Ansys Workbench 2026 R1" \
        "Multiphysics integration platform" runwb2
    fi

    if [ -x "$root/fluent/bin/fluent" ]; then
      # Fluent's only product bitmap is 16x16 (Addins/Images/fluent.png), too
      # small to be usable as a launcher icon, so use the Ansys mark.
      icon=ansys-generic
      desktop ansys2026r1-fluent.desktop "Ansys Fluent 2026 R1" \
        "Computational fluid dynamics" fluent
    fi

    if [ -x "$root/CFD-Post/bin/cfdpost" ]; then
      icon=$(install_icon "$root/CFD-Post/etc/icons/ansys-cfd-post-screen-800x480.png" ansys-cfdpost)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-cfdpost.desktop "Ansys CFD-Post 2026 R1" \
        "Post-processing for CFD results" cfdpost
    fi

    if [ -e "$root/icemcfd/linux64_amd/bin/icemcfd" ] || [ -e "$root/icemcfd/linux64_amd/icemcfd" ]; then
      # ICEM CFD only ships bitmaps (GIF/XBM) that desktops will not accept as
      # an application icon, so use the Ansys mark.
      icon=ansys-generic
      desktop ansys2026r1-icemcfd.desktop "Ansys ICEM CFD 2026 R1" \
        "Meshing and geometry tools" icemcfd
    fi

    if [ -x "$root/ACP/ACP.sh" ]; then
      icon=$(install_icon "$root/ACP/share/images/acp_scene_logo.png" ansys-acp)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-acp.desktop "Ansys ACP 2026 R1" \
        "Composite prep-post" acp
    fi

    if [ -x "$root/CEI/bin/ensight261" ] || [ -x "$root/CEI/bin/ensight" ]; then
      icon=$(install_icon "$root/CEI/ensight261gui/freedesktop/ensight261.png" ansys-ensight)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-ensight.desktop "Ansys EnSight 2026 R1" \
        "Scientific visualization" ensight
    fi

    # Optional products: only when that selection was built.
    if [ -x "$root/CFX/bin/cfx5" ]; then
      icon=$(install_icon "$root/commonfiles/CFX/etc/icons/wb_logo.png" ansys-cfx)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-cfx.desktop "Ansys CFX 2026 R1" "CFD solver" cfx5
    fi
    if [ -e "$root/TurboGrid/bin/cfxtg" ]; then
      icon=$(install_icon "$root/commonfiles/CFX/etc/icons/cfxtglogo.png" ansys-turbogrid)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-turbogrid.desktop "Ansys TurboGrid 2026 R1" \
        "Turbo machinery meshing" turbogrid
    fi
    if [ -e "$root/Electronics/Linux64/ansysedt" ]; then
      icon=$(install_icon "$root/Addins/Images/AnsysReportLogo.png" ansys-ansysedt)
      [ "$icon" = generic ] && icon=ansys-generic
      desktop ansys2026r1-ansysedt.desktop "Ansys Electronics Desktop 2026 R1" \
        "Electromagnetics simulation" ansysedt
    fi

    # Nothing should reference an icon that is not in the output.
    for entry in $out/share/applications/*.desktop; do
      name=$(sed -n 's/^Icon=//p' "$entry")
      if ! ls "$out"/share/icons/hicolor/*/apps/"$name.png" > /dev/null 2>&1; then
        echo "desktop entry $entry points at missing icon $name" >&2
        exit 1
      fi
    done
  '';

  passthru = {
    inherit unwrapped runtimeEnv installerEnv;
    # Name used by the other installers in this flake (abaqus, msc-marc).
    installerShell = installerEnv;
    shell = runtimeEnv;
  };

  meta = unwrapped.meta // {
    mainProgram = "ansys2026r1";
  };
}
