"""Remove metadata left when Xcode strips static SwiftPM framework executables."""
from pathlib import Path
import plistlib
import re
import sys


def clean(app, static_targets):
    folder = app / "Frameworks"
    if app.is_symlink() or folder.is_symlink():
        raise ValueError(f"Unexpected symlink in {app}")
    if not folder.exists():
        return
    for wrapper in folder.iterdir():
        if (wrapper.is_symlink() or not wrapper.is_dir() or wrapper.suffix != ".framework"
                or wrapper.stem not in static_targets):
            raise ValueError(f"Unexpected framework entry {wrapper}")
        # Xcode 26 builtin-copy -remove-static-executable may leave just the
        # Info.plist. An actual binary, resource or symlink needs investigation.
        entries = list(wrapper.iterdir())
        info = wrapper / "Info.plist"
        if entries:
            if entries != [info] or info.is_symlink() or not info.is_file():
                raise ValueError(f"Unexpected content in {wrapper}: {entries}")
            plist = plistlib.loads(info.read_bytes())
            if (plist.get("CFBundlePackageType") != "FMWK"
                    or plist.get("CFBundleExecutable", wrapper.stem) != wrapper.stem):
                raise ValueError(f"Unexpected framework metadata {info}")
            info.unlink()
        wrapper.rmdir()
        print("Removed static framework wrapper", wrapper.name)
    folder.rmdir()


if __name__ == "__main__":
    manifest = Path(sys.argv[2]).read_text()
    targets = set(re.findall(r'\.binaryTarget\(\s*name:\s*"([^"]+)"', manifest))
    clean(Path(sys.argv[1]), targets)
