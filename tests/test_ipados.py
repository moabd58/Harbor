"""Exercise packaging rejection paths without requiring Apple tools."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

from scripts.ipados import mpv, verify


class ArchivePlatform(unittest.TestCase):
    def test_device_and_simulator(self):
        mpv.check_platforms(["cmd LC_BUILD_VERSION", " platform 2", "platform IOS"], False)
        mpv.check_platforms(["platform 7", "platform iOS Simulator"], True)

    def test_mixed_or_unidentified_objects_fail(self):
        for output in ([], ["platform 2", "platform 1"], ["platform 7"], ["platform MACOS"]):
            with self.assertRaises(ValueError):
                mpv.check_platforms(output, False)


class IPADVerification(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.app = self.root / "Payload/Harbor.app"
        self.app.mkdir(parents=True)
        self.info = dict(UIDeviceFamily=[2], MinimumOSVersion="17.0",
                         CFBundleSupportedPlatforms=["iPhoneOS"],
                         CFBundlePackageType="APPL", CFBundleExecutable="Harbor")
        (self.app / "Harbor").touch(mode=0o700)
        (self.app / "Assets.car").write_bytes(b"fixture")
        self.platform = "IOS"
        self.link = "/usr/lib/libSystem.B.dylib"

    def tool(self, *args):
        if args[0] == "lipo":
            return "arm64"
        if args[1] == "vtool":
            return f"platform {self.platform}\nminos 17.0\n"
        if args[0] == "otool":
            return f"Harbor:\n  {self.link} (version)\n"
        return ""

    def rejects(self, reason):
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.info))
        with redirect_stdout(io.StringIO()), patch.object(verify, "output", self.tool):
            with self.assertRaisesRegex(ValueError, reason):
                verify.verify(self.app, "IOS", self.root)

    def test_arm64_macos_and_simulator_fail(self):
        for self.platform in ("MACOS", "IOSSIMULATOR"):
            self.rejects("Mach-O platform")

    def test_iphone_family_fails(self):
        self.info["UIDeviceFamily"] = [1, 2]
        self.rejects("iPad only")

    def test_unexpected_executable_fails(self):
        (self.app / "ffprobe").touch(mode=0o700)
        self.rejects("unexpected executable")

    def test_unresolved_framework_fails(self):
        self.link = "@rpath/Some.framework/Some"
        self.rejects("unexpected dynamic dependency")

    def test_absent_static_mpv_fails(self):
        self.rejects("linked mpv_create")
