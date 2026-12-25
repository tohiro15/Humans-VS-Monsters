"""Deploy the HVM-owned Administrators tab to an already installed SAM addon.
No vendor source is bundled or patched. Default is dry-run.
"""
from pathlib import Path
import argparse
import hashlib
import os
import tempfile

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sam-root", type=Path, required=True, help="Installed SAM addon's root")
    parser.add_argument("--apply", action="store_true", help="Install the HVM tab")
    parser.add_argument("--replace-owned", action="store_true", help="Replace an earlier HVM tab after saving a backup")
    args = parser.parse_args()
    root = args.sam_root.resolve(strict=True)
    tabs = (root / "lua" / "sam" / "menu" / "tabs").resolve(strict=True)
    if not tabs.is_relative_to(root) or not (tabs / "players.lua").is_file() or not (root / "lua" / "sam" / "menu" / "cl_init.lua").is_file():
        parser.error("Expected an installed compatible SAM addon; no files written")
    source = Path(__file__).with_name("hvm_admins.lua").read_bytes()
    marker = b"-- HVM-specific staff roster"
    owned_markers = (marker, b"-- HVM-specific, read-only staff activity report.")
    if not source.startswith(marker):
        parser.error("HVM tab source is unexpected")
    target = tabs / "hvm_admins.lua"
    if target.is_symlink() or target.resolve().parent != tabs:
        parser.error("Refusing to follow an unexpected target")
    prior = target.read_bytes() if target.exists() else None
    if prior == source:
        print("Already installed: " + hashlib.sha256(source).hexdigest())
        return
    if prior is not None and (not prior.startswith(owned_markers) or not args.replace_owned):
        parser.error("Different tab exists; use --replace-owned for an earlier HVM-owned tab only")
    backup = target.with_suffix(".lua.hvm-backup")
    if prior is not None and (backup.is_symlink() or backup.exists() and backup.read_bytes() != prior):
        parser.error("Existing backup differs; preserve it before replacing the tab")
    print(("Install" if args.apply else "Dry run") + ": " + str(target))
    if not args.apply:
        return
    if prior is not None and not backup.exists():
        with backup.open("xb") as f:
            f.write(prior)
    fd, filename = tempfile.mkstemp(prefix="hvm-admins-", suffix=".tmp", dir=tabs)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(source)
        os.replace(filename, target)
    finally:
        if os.path.exists(filename):
            os.unlink(filename)
    if target.read_bytes() != source:
        raise RuntimeError("Installed tab verification failed")
    print("Installed: " + hashlib.sha256(source).hexdigest())

if __name__ == "__main__":
    main()
