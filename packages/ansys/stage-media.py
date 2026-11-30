#!/usr/bin/env python3
"""Stage the Ansys 2026 R1 installation media for a given product selection.

The media is 13 ISOs (~98 GiB) holding 373 `.TGZ`/`.GZ` payload archives plus
a small skeleton of installer files.  Copying all of it into the build
directory would need 98 GiB of scratch space, so this script extracts only what
the selected products actually need.

The product manifests cannot tell us that set: `manifest/linx64/mapdl.xml`
lists 41 archives for Mechanical APDL where the installer unpacks 93.  The rest
(Workbench core, mono, the Python runtimes, `tp/*` ...) come from an internal
dependency graph the manifests do not expose.  The installer is therefore run
once against a payload-less skeleton first; it logs an `Extraction:` line for
each archive it intends to unpack, and that measured list is what gets staged.

Subcommands:
  skeleton  DISK1 installer files + one `261-N.dvd` marker per disc
  payload   extract the archives listed in --wanted
  list      print `disc<TAB>member` for every ISO member (debugging aid)
"""

import argparse
import json
import os
import subprocess
import sys

# Installer files that live on DISK1.  ``instcore/`` carries the Qt installer
# and the manifest index, ``util/*.pdf`` is mandatory (INSTALL exits 5 without
# it), and ``dev_configs/`` holds the per-product post-install scripts.
SKELETON_PREFIXES = (
    "INSTALL",
    "anssh.ini",
    "builddate.txt",
    "package.id",
    "LICENSE.TXT",
    "instcore",
    "manifest",
    "dev_configs",
    "util",
)


def bsdtar(*args, **kwargs):
    return subprocess.run(
        ["bsdtar", *args], check=True, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **kwargs
    )


def list_members(iso):
    """Archive members of an ISO, without the `.` / `./`-style noise."""
    out = []
    for line in bsdtar("-tf", iso).stdout.splitlines():
        name = line[2:] if line.startswith("./") else line
        if name and name != "." and not name.startswith("."):
            out.append(name)
    return out


def extract_member(iso, member, dest):
    """Stream one member out of an ISO straight to ``dest``."""
    os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
    with open(dest, "wb") as out:
        subprocess.run(["bsdtar", "-xOf", iso, member], check=True, stdout=out)


def build_index(isos):
    """Map media-relative member path -> ISO that contains it."""
    index = {}
    for iso in isos.values():
        for member in list_members(iso):
            index.setdefault(member, iso)
    return index


def cmd_skeleton(args):
    os.makedirs(args.media, exist_ok=True)
    disk1 = args.isos["1"]

    members = list_members(disk1)
    wanted = [
        m for m in members
        if any(m == p or m.startswith(p + "/") for p in SKELETON_PREFIXES)
    ]
    if not wanted:
        sys.exit("no installer skeleton found on DISK1")

    # One bsdtar call for the whole skeleton: it is only ~58 MiB.
    bsdtar("-xf", disk1, "-C", args.media,
           "--no-same-owner", "--no-same-permissions", *wanted)

    # INSTALL learns the disc count from the `261-N.dvd` markers and will not
    # look for media it does not expect, so every disc must be represented.
    for number, iso in args.isos.items():
        marker = f"261-{number}.dvd"
        dest = os.path.join(args.media, marker)
        extract_member(iso, marker, dest)

    print(f"staged {len(wanted)} skeleton files from DISK1 plus {len(args.isos)} disc markers")


def cmd_payload(args):
    with open(args.wanted) as handle:
        wanted = [line.strip() for line in handle if line.strip()]
    if not wanted:
        sys.exit(f"{args.wanted} lists no archives")

    index = build_index(args.isos)
    missing = [w for w in wanted if w not in index]
    if missing:
        sys.exit("archive(s) not present in any ISO:\n  " + "\n  ".join(missing[:20]))

    total = 0
    for member in wanted:
        dest = os.path.join(args.media, member)
        extract_member(index[member], member, dest)
        total += os.path.getsize(dest)

    print(f"staged {len(wanted)} archives, {total / 2**30:.2f} GiB compressed")


def cmd_list(args):
    for number in sorted(args.isos, key=int):
        for member in list_members(args.isos[number]):
            print(f"{number}\t{member}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["skeleton", "payload", "list"])
    parser.add_argument("--isos", required=True,
                        help="JSON object mapping disc number to ISO path")
    parser.add_argument("--media", help="media root to populate")
    parser.add_argument("--wanted", help="file listing archive paths to stage")
    args = parser.parse_args()
    args.isos = json.loads(args.isos)

    if args.command == "list":
        cmd_list(args)
    elif args.command == "skeleton":
        cmd_skeleton(args)
    else:
        cmd_payload(args)


if __name__ == "__main__":
    main()
