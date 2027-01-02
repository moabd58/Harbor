"""Publish feature/ipados to your public Harbor fork and collect the unsigned build."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
from zipfile import ZipFile

UPSTREAM = "HarborCommunity/Harbor"
BRANCH = "feature/ipados"
WORKFLOW = ".github/workflows/ipados-ipa.yml"
IPA = "Harbor-iPadOS-unsigned.ipa"
GH = ["gh", "api", "--hostname", "github.com"]


def output(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def api(endpoint, *args):
    return json.loads(output(*GH, endpoint, *args) or "{}")


def prepare_checkout(bundle, directory):
    """Import an incremental git bundle without executing code from the checkout."""
    with bundle.open("rb") as file:
        if file.readline().strip() not in (b"# v2 git bundle", b"# v3 git bundle"):
            raise ValueError("Expected a git bundle")
        prerequisites = []
        for line in file:
            if not line.strip():
                break
            if line.startswith(b"-"):
                prerequisites.append(line[1:41].decode("ascii"))
    if len(prerequisites) != 1 or not re.fullmatch("[0-9a-f]{40}", prerequisites[0]):
        raise ValueError("Expected one Harbor base commit")
    output("git", "init", "-q", directory)
    output("git", "fetch", "-q", "--depth=1", "--no-tags",
           f"https://github.com/{UPSTREAM}.git", prerequisites[0], cwd=directory)
    output("git", "bundle", "verify", bundle, cwd=directory)
    ref = "refs/heads/" + BRANCH
    output("git", "fetch", "-q", bundle, f"{ref}:{ref}", cwd=directory)
    sha = output("git", "rev-parse", "--verify", ref, cwd=directory)
    output("git", "merge-base", "--is-ancestor", prerequisites[0], sha, cwd=directory)
    return sha


def check_fork(repo, create, enable):
    endpoint = "repos/" + repo
    check = subprocess.run([*GH, endpoint], capture_output=True, text=True)
    if check.returncode:
        if not create or "HTTP 404" not in check.stderr:
            raise SystemExit(check.stderr)
        fork = api(f"repos/{UPSTREAM}/forks", "-X", "POST", "-f", "name=Harbor",
                   "-F", "default_branch_only=true")
        if fork["full_name"] != repo:
            raise SystemExit("Unexpected fork destination")
        for _ in range(30):
            time.sleep(3)
            check = subprocess.run([*GH, endpoint], capture_output=True, text=True)
            if not check.returncode:
                break
        else:
            raise SystemExit("Fork creation is pending or the fork is inaccessible")
    info = json.loads(check.stdout)
    if (info["full_name"] != repo or info["private"] or not info["fork"]
            or info["parent"]["full_name"] != UPSTREAM or not info["permissions"]["push"]):
        raise SystemExit("Expected your writable public fork of " + UPSTREAM)
    # A connector can push and read active runs without access to repository
    # administration. Avoid requesting admin settings for an active workflow.
    workflows = api(endpoint + "/actions/workflows?per_page=100")["workflows"]
    if any(w["path"] == WORKFLOW and w["state"] == "active" for w in workflows):
        return
    settings = endpoint + "/actions/permissions"
    if not api(settings)["enabled"]:
        if not enable:
            raise SystemExit("Actions is disabled on the fork")
        api(settings, "-X", "PUT", "-F", "enabled=true")
        if not api(settings)["enabled"]:
            raise SystemExit("Could not enable Actions")


def watch(repo, sha):
    base = f"repos/{repo}/actions/runs"
    for _ in range(36):
        runs = api(f"{base}?event=push&branch=feature%2Fipados&head_sha={sha}&per_page=100")
        matches = [r for r in runs["workflow_runs"]
                   if r["path"] == WORKFLOW and r["head_sha"] == sha and r["head_branch"] == BRANCH]
        if matches:
            break
        time.sleep(5)
    else:
        raise SystemExit("No matching push run. Check the fork's Actions settings and branch.")
    run = max(matches, key=lambda r: r["id"])
    print(run["html_url"], flush=True)
    previous = None
    for _ in range(480):
        if run["status"] != previous:
            previous = run["status"]
            print(previous, flush=True)
        if run["status"] == "completed":
            if run["conclusion"] == "success":
                return run
            subprocess.run(["gh", "run", "view", str(run["id"]), "-R", repo, "--log-failed"])
            raise SystemExit("Build concluded with " + str(run["conclusion"]))
        time.sleep(30)
        run = api(f"{base}/{run['id']}")
    raise SystemExit("Run is still pending. Check the printed URL.")


def verify_download(download, evidence, destination):
    # GitHub can serve the raw IPA or wrap it in an artifact ZIP.
    with ZipFile(download) as archive:
        if archive.namelist() == [IPA]:
            with archive.open(IPA) as src, destination.open("xb") as dst:
                shutil.copyfileobj(src, dst)
        else:
            download.rename(destination)
    with ZipFile(destination) as archive:
        if archive.testzip() or "Payload/Harbor.app/Info.plist" not in archive.namelist():
            raise ValueError("Invalid IPA or missing Harbor.app")
    digest = sha256()
    with destination.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    with ZipFile(evidence) as archive:
        checksum = archive.read(IPA + ".sha256")
        if checksum.decode().split() != [digest.hexdigest(), IPA]:
            raise ValueError("IPA checksum mismatch")
        report = archive.read("verification.txt")
        for expected in (b"OK Mach-O platform IOS\n", b"OK arm64 only", b"OK linked mpv_initialize",
                         b"OK linked avcodec_open2", b"Ready. libmpv client API"):
            if expected not in report:
                raise ValueError("Missing build evidence for " + expected.decode())
    return digest.hexdigest(), checksum, report


def collect(repo, run, tmp):
    records = api(f"repos/{repo}/actions/runs/{run['id']}/artifacts")["artifacts"]
    for name, filename in ((IPA, "download"), ("Harbor-iPadOS-verification", "evidence")):
        live = [a for a in records if a["name"] == name and not a["expired"]]
        if len(live) != 1:
            raise SystemExit("Missing or ambiguous artifact " + name)
        with (tmp / filename).open("xb") as out:
            subprocess.run([*GH, f"repos/{repo}/actions/artifacts/{live[0]['id']}/zip"],
                           stdout=out, check=True)
    digest, checksum, report = verify_download(tmp / "download", tmp / "evidence", tmp / IPA)
    folder = Path.cwd() / f"Harbor-build-{run['id']}-{run['run_attempt']}"
    folder.mkdir()
    (folder / (IPA + ".sha256")).write_bytes(checksum)
    (folder / "verification.txt").write_bytes(report)
    shutil.copyfile(tmp / IPA, folder / IPA)
    print(folder / IPA, (folder / IPA).stat().st_size, "bytes", digest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--owner", required=True, help="Must match the authenticated GitHub login")
    parser.add_argument("--bundle", type=Path, help="Import the supplied incremental Harbor git bundle")
    parser.add_argument("--publish", action="store_true", help="Push the feature branch and watch Actions")
    parser.add_argument("--create-fork", action="store_true", help="Create the public fork if missing")
    parser.add_argument("--enable-actions", action="store_true", help="Enable Actions on that fork if disabled")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        tmp = Path(temp)
        if args.bundle:
            root = tmp / "checkout"
            sha = prepare_checkout(args.bundle.resolve(), root)
        else:
            root = Path.cwd()
            if output("git", "branch", "--show-current") != BRANCH or output("git", "status", "--porcelain"):
                raise SystemExit("Run from a clean, committed feature/ipados checkout")
            sha = output("git", "rev-parse", "HEAD")
        output("git", "cat-file", "-e", f"{sha}:{WORKFLOW}", cwd=root)
        print(BRANCH, sha, flush=True)
        if not args.publish:
            print("Import checked. No remote changes requested.")
            return
        if api("user")["login"] != args.owner or args.owner.lower() == "harborcommunity":
            raise SystemExit("Use your own authenticated account for the public fork")
        repo = args.owner + "/Harbor"
        check_fork(repo, args.create_fork, args.enable_actions)
        subprocess.run(["git", "-c", "credential.https://github.com.helper=",
                        "-c", "credential.https://github.com.helper=!gh auth git-credential",
                        "push", f"https://github.com/{repo}.git", f"{sha}:refs/heads/{BRANCH}"],
                       cwd=root, check=True)
        collect(repo, watch(repo, sha), tmp)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(str(error)) from error
