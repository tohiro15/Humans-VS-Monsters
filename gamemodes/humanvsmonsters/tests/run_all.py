"""Run the isolated HVM checks from any directory. Requires Python, lupa and Node."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from lupa.lua51 import LuaRuntime

TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parent
GAME = ROOT / "gamemode"


def check_sources():
    # Compile without running the modules. Deployment overrides stay private.
    compile_lua = LuaRuntime().eval("function(s,n) local f,e=loadstring(s,n); return e end")
    sources = {}
    for path in sorted(GAME.rglob("*.lua")):
        if path.name.endswith(".local.lua"):
            continue
        name = path.relative_to(GAME).as_posix()
        source = path.read_text(encoding="utf-8-sig")
        error = compile_lua(source, "@" + name)
        if error:
            raise SyntaxError(error)
        sources[name] = source

    # HVM also ships standalone SAM modules and a shared compatibility addon.
    server = ROOT.parents[1]
    # Restrict Lua 5.1 compilation to project scripts. Workshop entities may use GLua operators.
    external = sorted((server / "addons/[admin-system] sam/lua/sam").rglob("*hvm*.lua"))
    external.append(server / "addons/hvm_huggy_compat/lua/autorun/hvm_huggy_compat.lua")
    external.append(server / "lua/autorun/server/autoworkshop.lua")
    for path in external:
        error = compile_lua(path.read_text(encoding="utf-8-sig"), "@" + path.relative_to(server).as_posix())
        if error:
            raise SyntaxError(error)

    # Only the ordered loader's direct includes. Preserve case even on Windows.
    paths = {}
    for realm, name in re.findall(r'^(shared|client|server)\("([^"]+)"\)', sources["shared.lua"], re.M):
        if name not in sources or name in paths:
            raise ValueError(f"Unknown or duplicate module: {name}")
        prefix = {"client": "cl_", "server": "sv_", "shared": "sh_"}[realm]
        if not Path(name).name.startswith(prefix):
            raise ValueError(f"Wrong realm for {name}: {realm}")
        paths[name] = realm
    print(f"Lua 5.1: {len(sources)} sources, {len(paths)} ordered modules, {len(external)} external scripts")


def main():
    check_sources()
    node = shutil.which("node")
    scripts = [TESTS / "mvp_smoke.py", *sorted(TESTS.glob("*_test.py")), *sorted(TESTS.glob("*_test.js"))]
    failed = []
    for path in scripts:
        interpreter = node if path.suffix == ".js" else sys.executable
        if not interpreter:
            print(f"{path.name}: Node.js required", file=sys.stderr)
            failed.append(path.name)
            continue
        result = subprocess.run(
            [interpreter, str(path)], cwd=ROOT, env=dict(os.environ, PYTHONUTF8="1"),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace",
        )
        if result.returncode:
            failed.append(path.name)
            print(path.name, result.stdout, sep="\n", file=sys.stderr)
    print(f"{len(scripts) - len(failed)}/{len(scripts)} passed")
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
