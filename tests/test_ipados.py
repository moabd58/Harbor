"""Exercise packaging rejection paths without requiring Apple tools."""
from contextlib import redirect_stdout
from hashlib import sha256
import io
import json
import subprocess
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

from zipfile import ZipFile

from scripts.ipados import deliver, mpv, verify


class ArchivePlatform(unittest.TestCase):
    def test_extracts_only_ios_static_libraries(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "support.zip"
            with ZipFile(archive, "w") as files:
                files.writestr("include/api.h", b"header")
                for platform in ("ios", "isimulator", "macos", "maccatalyst", "tvos", "xros"):
                    files.writestr(f"lib/{platform}/thin/arm64/lib/support.a", b"library")
                    files.writestr(f"pkgconfig-example/{platform}/arm64/support.pc", b"config")
            mpv.extract_support(archive)
            for folder in ("lib", "pkgconfig-example"):
                self.assertEqual({f.name for f in (root / folder).iterdir()}, {"ios", "isimulator"})
            self.assertEqual((root / "include/api.h").read_bytes(), b"header")

    def test_retains_moltenvk_xcframework_input_for_both_ios_sdks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "vulkan.zip"
            framework = Path("lib/MoltenVK.xcframework")
            with ZipFile(archive, "w") as files:
                for tag in ("ios-arm64", "ios-arm64_x86_64-simulator", "macos-arm64_x86_64",
                            "ios-arm64_x86_64-maccatalyst"):
                    files.writestr(str(framework / tag / "libMoltenVK.a"), b"library")
                files.writestr("pkgconfig-example/ios/arm64/vulkan.pc", b"config")
            mpv.extract_support(archive)
            self.assertEqual({f.name for f in (root / framework).iterdir()},
                             {"ios-arm64", "ios-arm64_x86_64-simulator"})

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
        self.arch = "arm64"
        self.platform = "IOS"
        self.link = "/usr/lib/libSystem.B.dylib"

    def tool(self, *args):
        if args[0] == "lipo":
            return self.arch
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

    def test_static_framework_metadata_cleanup(self):
        from scripts.ipados import clean_frameworks

        frameworks = self.app / "Frameworks"
        wrapper = frameworks / "Libswresample.framework"
        wrapper.mkdir(parents=True)
        (wrapper / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundlePackageType": "FMWK", "CFBundleExecutable": "Libswresample"
        }))
        clean_frameworks.clean(self.app, {"Libswresample"})
        self.assertFalse(frameworks.exists())

    def test_framework_cleanup_rejects_binaries_unknown_names_resources_and_symlinks(self):
        from scripts.ipados import clean_frameworks

        framework = self.app / "Frameworks" / "Libmpv.framework"
        framework.mkdir(parents=True)
        with self.assertRaises(ValueError):
            clean_frameworks.clean(self.app, {"Libavcodec"})
        for name in ("Libmpv", "resource.txt", "Info.plist"):
            item = framework / name
            if name == "Info.plist":
                item.symlink_to(self.app / "Harbor")
            else:
                item.write_bytes(b"keep")
            with self.assertRaises(ValueError):
                clean_frameworks.clean(self.app, {"Libmpv"})
            self.assertTrue(item.exists())
            item.unlink()

    def test_arm64_macos_and_simulator_fail(self):
        for self.platform in ("MACOS", "IOSSIMULATOR"):
            self.rejects("Mach-O platform")

    def test_device_always_requires_arm64_even_on_intel_host(self):
        self.arch = "x86_64"
        self.rejects("arm64 only")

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

class ArtifactDownload(unittest.TestCase):
    """Synthetic ZIP contents only. Apple SDK checks run in the macOS job."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.raw = self.root / "raw.zip"
        self.evidence = self.root / "evidence.zip"
        with ZipFile(self.raw, "w") as archive:
            archive.writestr("Payload/Harbor.app/Info.plist", b"test fixture")
        self.digest = sha256(self.raw.read_bytes()).hexdigest()
        self.report = "\n".join(["OK Mach-O platform IOS", "OK arm64 only", "OK linked mpv_initialize",
                                  "OK linked avcodec_open2", "Ready. libmpv client API"])

    def evidence_zip(self):
        with ZipFile(self.evidence, "w") as archive:
            archive.writestr(deliver.IPA + ".sha256", self.digest + "  " + deliver.IPA)
            archive.writestr("verification.txt", self.report)

    def test_raw_and_wrapped(self):
        self.evidence_zip()
        wrapped = self.root / "wrapped.zip"
        with ZipFile(wrapped, "w") as archive:
            archive.write(self.raw, deliver.IPA)
        for file in (wrapped, self.raw):
            digest, _, _ = deliver.verify_download(file, self.evidence, self.root / file.stem)
            self.assertEqual(digest, self.digest)

    def test_tampered_download(self):
        self.digest = "0" * 64
        self.evidence_zip()
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            deliver.verify_download(self.raw, self.evidence, self.root / "result")

    def test_simulator_report_rejected(self):
        self.report = self.report.replace("IOS", "IOSSIMULATOR")
        self.evidence_zip()
        with self.assertRaisesRegex(ValueError, "Missing build evidence"):
            deliver.verify_download(self.raw, self.evidence, self.root / "result")


class PackageInput(unittest.TestCase):
    def test_missing_device_bundle_reports_build_step(self):
        import shutil

        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            script = base / "scripts/ipados/package.sh"
            script.parent.mkdir(parents=True)
            shutil.copyfile(Path(__file__).parents[1] / "scripts/ipados/package.sh", script)
            result = subprocess.run(["bash", script], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("iphoneos/Products/Harbor.app", result.stderr)
            self.assertIn("scripts/ipados/build.sh iphoneos", result.stderr)
            self.assertFalse(list(base.rglob("*.ipa")))
            self.assertFalse(list(base.rglob("pack.*")))

class ForkAccess(unittest.TestCase):
    @patch.object(deliver, "api")
    @patch.object(deliver.subprocess, "run")
    def test_active_workflow_needs_no_admin_access(self, run, api):
        repo = "example/Harbor"
        run.return_value = subprocess.CompletedProcess([], 0, stdout=json.dumps({
            "full_name": repo, "private": False, "fork": True,
            "parent": {"full_name": deliver.UPSTREAM}, "permissions": {"push": True},
        }))
        api.return_value = {"workflows": [{"path": deliver.WORKFLOW, "state": "active"}]}
        deliver.check_fork(repo, create=False, enable=True)
        api.assert_called_once_with("repos/" + repo + "/actions/workflows?per_page=100")
