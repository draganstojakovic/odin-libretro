#!/usr/bin/env python3
"""Build the C fixtures the tests use when RETRO_FIXTURES is set (Windows, Wine, CI).

  python3 tools/build_c_fixtures.py --out DIR --cc "clang --target=x86_64-pc-windows-msvc ..." --windows

Produces DIR/abi_{constants,enums,structs}.exe and the dummy core libraries (names match
retro/cc_test.odin). The compiler command must accept gcc-style flags (clang does, on Windows too).
"""
import argparse, os, shlex, subprocess, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
VARIANTS = {  # same names and defines as DUMMY_FIXTURE_NAMES / DUMMY_DEFINES in retro/cc_test.odin
    "dummy": [],
    "dummy_omit_unserialize": ["-DDUMMY_OMIT_UNSERIALIZE"],
    "dummy_api2": ["-DDUMMY_API_VERSION=2"],
    "dummy_omit_controller_port": ["-DDUMMY_OMIT_CONTROLLER_PORT"],
    "dummy_load_fails": ["-DDUMMY_LOAD_FAILS"],
    "dummy_special_ok": ["-DDUMMY_SPECIAL_OK"],
}

ap = argparse.ArgumentParser()
ap.add_argument("--out", required=True)
ap.add_argument("--cc", required=True, help="compiler command, e.g. 'clang --target=...'")
ap.add_argument("--windows", action="store_true", help="use .exe / .dll (default: by host OS)")
a = ap.parse_args()

win = a.windows or sys.platform == "win32"
exe, lib = (".exe", ".dll") if win else ("", ".so")
cc = shlex.split(a.cc)
inc = ["-I", os.path.join(ROOT, "third_party")]
td = os.path.join(ROOT, "retro", "testdata")
os.makedirs(a.out, exist_ok=True)

def run(cmd):
    print(" ".join(shlex.quote(c) for c in cmd))
    subprocess.run(cmd, check=True)

for name in ("constants", "enums", "structs"):
    run(cc + inc + ["-o", os.path.join(a.out, f"abi_{name}{exe}"), os.path.join(td, f"abi_{name}.c")])
for name, defs in VARIANTS.items():
    extra = [] if win else ["-fPIC"]
    run(cc + ["-shared"] + extra + inc + defs + ["-o", os.path.join(a.out, name + lib), os.path.join(td, "dummy_core.c")])
