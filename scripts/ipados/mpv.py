"""Build LGPL mpv and FFmpeg with MPVKit and export a local Swift package."""
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
LOCK = HERE / "mpv.lock.json"
RESIZE = HERE / "mpv-resize.patch"
PINS = json.loads(LOCK.read_text())
NATIVE = HERE.parents[1] / "src-tauri/ipados/native"
LOCAL = {"Libmpv", "Libavcodec", "Libavdevice", "Libavfilter", "Libavformat",
         "Libavutil", "Libswresample", "Libswscale"}


def run(*args, cwd=None):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=cwd, check=True)


def checkout(path, repo, commit):
    run("git", "init", "-q", path)
    run("git", "fetch", "--depth=1", "https://github.com/" + repo, commit, cwd=path)
    run("git", "checkout", "--detach", commit, cwd=path)


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def prepare(driver):
    dist = driver / "dist"
    dist.mkdir()
    for name, (tag, commit) in PINS["sources"].items():
        path = dist / f"{name}-{tag}"
        checkout(path, "mpv-player/mpv" if name == "libmpv" else "FFmpeg/FFmpeg", commit)
        # The driver skips both clone and patch when a checkout already exists.
        for patch in sorted((driver / "Sources/BuildScripts/patch" / name).glob("*.patch")):
            if patch.name == "0004-default-tls-verify-off.patch":
                continue
            run("git", "apply", patch, cwd=path)
        if name == "libmpv":
            run("git", "apply", RESIZE, cwd=path)
    for name, (version, sha, url) in PINS["dependencies"].items():
        path = dist / f"{name}-{version}"
        path.mkdir()
        archive = path / f"{name}.zip"
        run("curl", "--proto", "=https", "-fsSL", "--retry", "3", url, "-o", archive)
        if digest(archive) != sha:
            raise ValueError(f"Bad checksum: {url}")
        run("unzip", "-q", archive, "-d", path)
    scripts = driver / "Sources/BuildScripts/XCFrameworkBuild"
    main = scripts / "main.swift"
    # Neither the macOS JIT nor the GPL-only Samba stack belongs in this build.
    text = main.read_text()
    for lib in ("Smbclient", "LuaJIT"):
        text = text.replace(f"try Build{lib}().buildALL()", "")
    main.write_text(text)
    base = scripts / "base.swift"
    # Fail closed if a version/path changes instead of using unverified downloads.
    text = base.read_text()
    start = text.index('            try! Utility.launch(path: "wget"')
    end = text.index("\n        }", start)
    base.write_text(text[:start] + '            fatalError("Missing verified dependency")' + text[end:])


def manifest(text):
    # Keep the pinned upstream linker settings and checksums for support libraries.
    header = text[:text.index('        .library(\n            name: "MPVKit-GPL"')]
    targets = text[text.index("    targets: [\n        .target("):text.index('        .target(\n            name: "_MPVKit-GPL"')]
    targets = targets.replace('.target(name: "Libluajit", condition: .when(platforms: [.macOS])),', '')
    blocks = re.findall(r'        \.binaryTarget\(\s*name: "([^"]+)",(.*?)\n        \)', text, re.S)
    names = set()
    for name, body in blocks:
        if name.endswith("-GPL") or name in {"Libluajit", "Libsmbclient"}:
            continue
        names.add(name)
        if name in LOCAL:
            body = f' path: "{name}.xcframework"'
        elif not re.search(r'checksum: "[a-f0-9]{64}"', body):
            raise ValueError(f"Missing pinned SwiftPM checksum for {name}")
        targets += f'        .binaryTarget(name: "{name}",{body}),\n'
    if not LOCAL <= names or len(names) != 28:
        raise ValueError(f"Unexpected MPVKit products: {names}")
    return header + "    ],\n" + targets + "    ]\n)\n"


def check_platforms(lines, simulator):
    expected = {"7", "IOSSIMULATOR"} if simulator else {"2", "IOS"}
    found = False
    for line in lines:
        fields = line.split()
        if fields and fields[0] == "platform":
            value = "".join(fields[1:]).replace("_", "").upper()
            if value not in expected:
                raise ValueError(f"Wrong Mach-O archive platform: {value}")
            found = True
    if not found:
        raise ValueError("No LC_BUILD_VERSION platform in Apple archive")


def verify(directory):
    for name in LOCAL:
        framework = directory / f"{name}.xcframework"
        libs = plistlib.loads((framework / "Info.plist").read_bytes())["AvailableLibraries"]
        variants = set()
        for lib in libs:
            if lib["SupportedPlatform"] != "ios" or "arm64" not in lib["SupportedArchitectures"]:
                raise ValueError(f"Wrong architecture/platform: {lib}")
            variants.add(lib.get("SupportedPlatformVariant", "device"))
            binary = framework / lib["LibraryIdentifier"] / lib["LibraryPath"] / name
            run("xcrun", "lipo", binary, "-verify_arch", "arm64")
            # Read the archive members too. Both macOS and iOS can be arm64.
            with subprocess.Popen(["xcrun", "otool", "-arch", "arm64", "-l", binary],
                                  text=True, stdout=subprocess.PIPE) as process:
                check_platforms(process.stdout, lib.get("SupportedPlatformVariant") == "simulator")
                if process.wait() != 0:
                    raise ValueError(f"Cannot inspect {binary}")
        if variants != {"device", "simulator"}:
            raise ValueError(f"Missing SDK slice for {name}")


def build():
    key = digest(LOCK) + digest(RESIZE) + digest(Path(__file__)) + subprocess.check_output(
        ["xcodebuild", "-version"], text=True)
    marker = NATIVE / "build-id"
    if marker.exists() and marker.read_text() == key:
        verify(NATIVE)
        return
    with tempfile.TemporaryDirectory(dir=NATIVE.parent) as tmp:
        driver = Path(tmp) / "MPVKit"
        checkout(driver, "mpvkit/MPVKit", PINS["driver"])
        prepare(driver)
        run("make", "build", "platform=ios", cwd=driver)
        package = Path(tmp) / "package"
        package.mkdir()
        for name in LOCAL:
            run("unzip", "-q", driver / f"dist/release/{name}.xcframework.zip", "-d", package)
        for name in ["_MPVKit", "_FFmpeg"]:
            shutil.copytree(driver / "Sources" / name, package / "Sources" / name)
        (package / "Package.swift").write_text(manifest((driver / "Package.swift").read_text()))
        notices = package / "Licenses"
        notices.mkdir()
        shutil.copy(LOCK, notices)
        shutil.copy(RESIZE, notices)
        shutil.copy(driver / "LICENSE", notices / "MPVKit-LGPL.txt")
        for name, (version, _) in PINS["sources"].items():
            for doc in (driver / "dist" / f"{name}-{version}").iterdir():
                if doc.is_file() and doc.name.upper().startswith(("LICENSE", "COPYING", "COPYRIGHT")):
                    shutil.copy(doc, notices / f"{name}-{doc.name}.txt")
        verify(package)
        if NATIVE.exists():
            shutil.rmtree(NATIVE)
        package.rename(NATIVE)
        marker.write_text(key)


if __name__ == "__main__":
    build()
