"""Relink the four Windows x64 variants from a trusted, complete Ninja build."""
import json
from pathlib import Path
import subprocess as sp
import sys

FLUTTER = "95122026668d749d712dbdb069255e7385e5029f"
ANGLE = "a8d74ca3e5e9e4ffa241330ceedcbe302443e472"
PHASE = """  if (next <= start_time_) {
    next = start_time_ + frame_interval;
  }
  start_time_ = next;
"""
SYNC = "    swapInterval = 1;\n"


def insert(source, anchor, change):
    if source.count(anchor) != 1:
        raise ValueError(f"Unexpected source near {anchor}")
    return source.replace(anchor, change + anchor)


def main(out, dest, ninja):
    repo = out.parents[3]
    angle = out.parents[1] / "flutter/third_party/angle"
    for root, rev in [(repo, FLUTTER), (angle, ANGLE)]:
        if sp.check_output(["git", "rev-parse", "HEAD"], cwd=root).decode().strip() != rev:
            raise ValueError(f"Expected {rev} at {root}")
    if not (out / "flutter_windows.dll").is_file() or dest.is_relative_to(repo):
        raise ValueError("Build host_release first and use a new external destination")
    if any(ch.isspace() for ch in str(dest)):
        raise ValueError("Use a destination without spaces")

    def tool(*args):
        return sp.check_output([str(ninja), "-t", *args], cwd=out).decode().strip()

    base, = [e["command"] for e in json.loads(tool("compdb", "-x", "solink"))
             if e["output"] == "flutter_windows.dll"]
    dest.mkdir(parents=True)
    for variant in "ABCD":
        folder = dest / variant
        folder.mkdir()
        link = base
        for suffix, root, anchor, change in [
            ("flutter_windows_source.flutter_windows_engine", repo,
             "  embedder_api_.OnVsync(engine_, baton, next.count(),",
             PHASE if variant in "BD" else ""),
            ("angle_d3d11_backend.SwapChain11", angle,
             "    // Use IDXGISwapChain1::Present1 with a dirty rect if DXGI 1.2 is available.",
             SYNC if variant in "CD" else ""),
        ]:
            obj, = [x for x in link.split() if x.endswith("/" + suffix + ".obj")]
            cmd = tool("commands", "-s", obj)
            src, = [x for x in cmd.split() if x.endswith((".cc", ".cpp"))]
            path = (out / src).resolve()
            data = sp.check_output(["git", "show", "HEAD:" + path.relative_to(root).as_posix()],
                                   cwd=root).decode()
            local = folder / path.name
            local.write_text(insert(data, anchor, change), encoding="utf8")
            target = (folder / (suffix + ".obj")).as_posix()
            cmd = cmd.split(" /Fd")[0]
            cmd = cmd.replace(src, local.as_posix()).replace("/Fo" + obj, "/Fo" + target)
            if "/Fo" + target not in cmd or local.as_posix() not in cmd:
                raise ValueError("Unexpected compiler command")
            cmd += f' /I"{path.parent.as_posix()}" /clang:-ffile-prefix-map={folder.as_posix()}=motion'
            sp.run(cmd, cwd=out, executable=str((out / cmd.split()[0]).resolve()), check=True)
            link = link.replace(obj, target)

        prefix, args = link.split(" link.exe ", 1)
        if any(flag + "./flutter_windows.dll" not in args for flag in ["/OUT:", "/PDB:", "/IMPLIB:"]):
            raise ValueError("Unexpected linker destinations")
        args = args.replace("./flutter_windows.dll", (folder / "flutter_windows.dll").as_posix())
        rsp = folder / "engine.rsp"
        rsp.write_text(args.replace(" obj/", "\nobj/") + " /PDBALTPATH:flutter_windows.dll.pdb",
                       encoding="utf8")
        sp.run(prefix + ' link.exe @"' + rsp.as_posix() + '"', cwd=out, check=True)
        print("Built", variant, flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: python engine/build.py HOST_RELEASE NEW_DIRECTORY NINJA_EXE")
    main(*(Path(p).resolve() for p in sys.argv[1:]))
