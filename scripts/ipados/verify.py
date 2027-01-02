"""Check extracted Xcode products, including static linking and Tauri's asset keys."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def require(ok, message):
    if not ok:
        raise ValueError(message)
    print("OK", message)


def output(*args):
    return subprocess.check_output(args, text=True)


def verify(app, platform, frontend):
    device = platform == "IOS"
    require(platform in ("IOS", "IOSSIMULATOR"), "known Apple platform")
    require(app.name == "Harbor.app" and app.is_dir(), "Harbor.app exists")
    if device:
        require(app.parent.name == "Payload" and list(app.parent.iterdir()) == [app],
                "exactly one application under Payload")
        require(not (app / "_CodeSignature").exists() and not (app / "embedded.mobileprovision").exists(),
                "no signing resources")
    plist = app / "Info.plist"
    print(output("plutil", "-lint", plist))
    info = plistlib.loads(plist.read_bytes())
    require(info["UIDeviceFamily"] == [2] and info["MinimumOSVersion"] == "17.0",
            "iPad only, minimum iPadOS 17.0")
    require(info["CFBundleSupportedPlatforms"] == ["iPhoneOS" if device else "iPhoneSimulator"],
            "plist matches SDK")
    require(info["CFBundlePackageType"] == "APPL" and info["CFBundleExecutable"] == "Harbor",
            "application executable declared")
    binary = app / info["CFBundleExecutable"]
    require(binary.is_file() and os.access(binary, os.X_OK), "executable exists")
    require((app / "Assets.car").stat().st_size > 0, "compiled asset catalog")
    for path in app.rglob("*"):
        if path.is_symlink() or path.suffix.lower() in (".dll", ".exe", ".so", ".dylib", ".framework", ".a"):
            raise ValueError(f"unexpected sidecar {path}")
        if path.is_file() and path != binary:
            if os.access(path, os.X_OK) or re.search(r"Mach-O|ELF|PE32", output("file", "-b", path)):
                raise ValueError(f"unexpected executable {path}")
    print(output("file", binary))
    expected_arch = "arm64" if device else os.uname().machine
    require(expected_arch in ("arm64", "x86_64"), "supported Apple CPU")
    require(output("lipo", "-archs", binary).strip() == expected_arch, expected_arch + " only")
    metadata = output("xcrun", "vtool", "-show-build", binary)
    print(metadata)
    require(re.findall(r"\bplatform\s+(\w+)", metadata) == [platform], "Mach-O platform " + platform)
    require(re.findall(r"\bminos\s+([\d.]+)", metadata) == ["17.0"], "Mach-O minimum OS")
    links = output("otool", "-L", binary)
    print(links)
    for line in links.splitlines()[1:]:
        if not line.strip().startswith(("/System/Library/", "/usr/lib/")):
            raise ValueError(f"unexpected dynamic dependency {line}")
    symbols = output("xcrun", "nm", "-U", binary)
    for symbol in ("mpv_create", "mpv_initialize", "mpv_command", "mpv_wait_event", "avcodec_open2"):
        require(re.search(r" [Tt] _" + symbol + r"$", symbols, re.M), "linked " + symbol)
    require((app / "roots.pem").stat().st_size > 0, "TLS roots")
    require((app / "Licenses/mpv.lock.json").is_file(), "native dependency notices")
    data = binary.read_bytes()
    html = (frontend / "index.html").read_text()
    assets = re.findall(r'(?:src|href)="(/assets/[^"]+\.(?:js|css))"', html)
    require(any(a.endswith(".js") for a in assets), "built JavaScript entry")
    require("media-src 'none'" in html and "frame-src 'none'" in html,
            "iPad entry blocks WebKit playback")
    # The bootstrap loads the main React application asynchronously.
    for extension in ("js", "css"):
        chunks = sorted((frontend / "assets").glob(f"main-*.{extension}"))
        require(chunks, f"React main {extension} chunk")
        assets.extend("/" + chunk.relative_to(frontend).as_posix() for chunk in chunks)
    for asset in ["/index.html", *assets]:
        require((frontend / asset[1:]).stat().st_size > 0 and asset.encode() in data,
                "Tauri asset " + asset)


if __name__ == "__main__":
    verify(Path(sys.argv[1]), sys.argv[2], Path("dist-ipados"))
