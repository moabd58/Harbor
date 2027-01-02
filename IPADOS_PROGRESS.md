# Harbor iPadOS implementation log

## Phase 1 — audit and gates

Clean shallow clone of HarborCommunity/Harbor beta-branch 7d7658c703ae46bff26648a76d30df37cb8a600c. Ran `git switch -c feature/ipados`. No previous progress file. Only beta-branch and main advertised. No matching iOS port found in branch, PR search or tree beyond icons. Read root, src, player, tests, src-tauri and harbor-core AGENTS. Upstream remains MIT.

Linux x86_64, two CPUs, 8 GiB, Node 24.22.3, installed pnpm 11.9.0 and Rust 1.101.0 with Apple ARM64 targets. No Apple SDK, Swift or Xcode. GitHub reports pull only. Authorized `gh repo fork HarborCommunity/Harbor --clone=false --remote=false` returned HTTP 403 Resource not accessible by integration. moabd58/Harbor unavailable. No Actions run or IPA yet. Resume by checking fork permissions before push.

- `pnpm install --frozen-lockfile` passed (TS 5.8.3, Vite 7.3.2). Initial `pnpm run typecheck` hit Node heap limit, retried with NODE_OPTIONS=--max-old-space-size=6144.
- `cargo test --locked --manifest-path harbor-core/Cargo.toml --all-targets` passed 75.
- Desktop, phone, Android TV and web TV use Vite with distinct entry transforms. iPad should boot main directly, avoid the JNI readiness handshake, and reuse the size-aware tablet shell and mobile mpv session protocol. Desktop crate unconditionally pulls process, gamepad, Discord, cast and other platform libraries. Use an independent Tauri staticlib like the existing separate module crates, sharing Rust source files, core ranking, safe fetch, thumbnail cache and storage. No desktop binaries. Reuse the existing iOS icons.

## Acceptance sequence

1. Audit and baseline above.
2. Local production bundle, Tauri staticlib, iPad family, 17.0 XcodeGen target. Require launch on simulator.
3. Device and simulator compilation, IPA structure and Apple platform checks. Require actual Actions upload.
4. Pin MPVKit, mpv and FFmpeg, link both slices, require mpv symbols and real playback with tracks.
5. Validate storage, Files, sharing, history, callbacks and playback lifecycle on iPad.
6. Test responsive controls, split view, landscape, keyboard, RTL and VoiceOver.
7. Regression checks and final CI with checksum. Record run link, artifact size and device matrix before calling complete.

## Phase 2 — foundation after 470df76

Added src-tauri/ipados with its own Cargo.lock (Tauri 2.13.1), XcodeGen project.yml, Swift entry, Tauri config and scoped capabilities. scripts/ipados/build.sh prepares assets, builds staticlib and uses explicit products directories. package.json and vite.config.ts select a single Safari 17 main entry. src/lib/platform.ts enables Harbor's tablet shell. No desktop dependencies added to main crate.

- `cargo generate-lockfile` succeeded in src-tauri/ipados. `CARGO_PROFILE_DEV_DEBUG=0 cargo check --locked --target aarch64-apple-ios` reached objc2-exception-helper and failed without clang/xcrun. Linux `pnpm exec tauri ios --help` has no ios subcommand. Based entry, libraries and target settings on the upstream Tauri iOS template. Python jsonschema validation against installed Tauri CLI schema, YAML parsing and `bash -n scripts/ipados/build.sh` passed.
- XcodeGen generation, compilation and boot pending on macOS. No device or simulator build. Local frontend checks in progress.

## Phase 3 — pipeline after ab5d7ec, execution blocked

Checked actions/runner-images macos-15-arm64 inventory for /Applications/Xcode_26.3.app and actions/upload-artifact latest v7.0.2. Added .github/workflows/ipados-ipa.yml and scripts/ipados/{package.sh,verify.py}. `actionlint .github/workflows/ipados-ipa.yml` (1.7.12), YAML, Python syntax and Bash syntax passed. `scripts/ipados/package.sh` correctly failed with absent Harbor.app. `gh repo view moabd58/Harbor --json viewerPermission,parent` still cannot resolve and Actions permissions returned 404. No authorized write destination. First IPA gate remains unmet. Continue native work without publishing the foundational revision.

## Phase 4 — native playback after fedd59b

- scripts/ipados/mpv.py and mpv.lock.json pin MPVKit bd682fe7b51154c8e3f1c6d6ccbcbdc58a8c107d, mpv v0.42.0 b0841e8c4d156b8403dc1876c4cbd9011eb583f3, FFmpeg n9.1 74e4393595cf2b5857f0da925c4e0dd74ea306e5 and support archive hashes from GitHub Releases. Checked upstream make platform=ios includes isimulator. Generated SwiftPM manifest from pinned driver locally, 28 products including eight local framework targets. Applied all driver patches to the exact mpv checkout with git apply. Removed script-dependent player options after inspecting patched options/options.c.
- Added src-tauri/ipados/Sources/{Bridge,Player}.swift, Rust native.rs and Xcode dependencies. Only allow listed operations. Use a serial queue for libmpv, coalesced wakeups, a Metal layer behind WKWebView, verified TLS with bundled roots, AVAudioSession interruptions and Now Playing. Reuse session snapshots in src/lib/player/android-mpv.ts through main-ipados.ts, Vite and player hooks. Require linked mpv and FFmpeg symbols in verify.py. Parsing Swift via tree-sitter-swift, actionlint, bash syntax and rustfmt passed. Source build/link, playback and IPA unverified.
- Larger-heap baseline typecheck exited 0. Python unittest discovery ran 34 with one skipped, no failures. Desktop check with empty TAURI_CONFIG bundle resources/externalBin failed on missing system glib-2.0.pc. iPad Vite build in progress.

## Phase 5 — services after a273fab

- First `NODE_OPTIONS=--max-old-space-size=6144 pnpm run build:ipados` succeeded in 3m 1s, 12,223 modules. Existing game art URL, dynamic import, Lottie eval and large chunk warnings. This is frontend output only.
- Added Services.swift and typed Rust command entry points in native.rs/lib.rs. Keychain replaces credentials file IPC. Library Local action requests an in-place security-scoped document. Opaque tokens map to the last selection in memory and access ends on teardown. Existing share-link action now presents a popover with clipboard fallback. Reused Harbor's deep-link listener. Swift syntax parsed, runtime unavailable. Native music backup restore and persistent document bookmarks remain unsupported.
- Retrying Rust type analysis only with DOCS_RS=1, the objc2 helper's documented no-link mode. This skips native compilation of that helper and cannot qualify as an Apple build.

## Phase 6 — adaptive UI after 60535bf

- App.tsx routes iPad edge swipes through existing back handlers. ipad-navigation.ts reverses direction for RTL. src/styles/ipados.css adds insets, larger touch targets, focus and reduced motion. Suppressed desktop window and hybrid title controls. Player uses touch gestures in both shell modes. Existing usePhoneShell changes on matchMedia for 960 by 560 or wider/taller. No device measurements.
- Ran the single-file Node command on tests/player-ipados.test.ts with a deliberately wrong expected PiP capability (failed), restored it and passed. Vite+ 1.5.1 formatted 22 files and linted 17 TS/TSX files with no lint findings. Existing Vite+ config-load warnings include awards alias resolution and deprecated esbuild options. Expanded player, navigation and subtitle regressions and pnpm run build pending.

## Phase 7 — verification, first iteration after ea5fb3e

Selected 73 Node test files passed (mobile loading/search, phone navigation, Android player, initial volume, resume, room names, subtitle suite). Linux-system Tauri build stopped during Capstan JDK fetch. This Linux machine has a JRE but lacks jmods, desktop GLib development files and Apple tools. The iOS Rust type-only pass exposed duplicate macro exports from shared settings and iPad secret commands. Renamed the Rust symbols to keychain_read/write, preserving secrets_read/write IPC names with the Tauri rename attribute. Added the shared Stremio auth command. Added simulator readiness smoke and optional separate signing scripts and workflow steps. No Apple test executed. Fork still returned 404.

### Type-analysis result

Second `DOCS_RS=1 CARGO_PROFILE_DEV_DEBUG=0 cargo check --target aarch64-apple-ios` succeeded after the Keychain macro fix with only shared phone/music cfg warnings. Added check-cfg declarations for those other-platform names and started the locked equivalent for aarch64-apple-ios-sim. Neither run links the Apple libraries. Cargo clean removed only generated desktop debug output to conserve disk. Node build still running.

- Connected native subtitle visibility and a restricted style property list, disabled embedded HTML media and frames in the iPad entry, updated the desktop window adapter and made the Vite config path explicit. Added tests/test_ipados.py for verifier rejection cases. Python discovery now 39 tests, one skip, no failures. Checked latest action release tags and verified Xcode 26.3 SDK inventory.

### Regression and packaging iteration after 5654dad

- `NODE_OPTIONS=--max-old-space-size=6144 pnpm run build` passed TypeScript project build and the existing desktop frontend production build (12,234 modules). The separate 15-file Node regression group failed at tests/theme-harbor-phone-shell.test.ts because its CommonJS evaluator cannot parse import.meta. Replaced the new read with a Vite define guarded for Node. Reran the complete group, all 15 passed. The 73-file and 15-file groups overlap.
- `DOCS_RS=1 CARGO_BUILD_JOBS=1 CARGO_PROFILE_DEV_DEBUG=0 cargo check --locked --target aarch64-apple-ios-sim` passed in 6m 36s, type analysis only. Running the final iPad frontend production build, followed by typecheck and locked Rust device check.
- Made Swift C exports public and disabled the Debug dylib. Simulator smoke signs the simulator ad hoc. Checked upload-artifact v7 and download-artifact v8 raw file support and enabled direct IPA download. Added Mach-O object platform validation for the eight local frameworks and React chunk checks. Downloaded libuchardet-all.zip matches the lock SHA-256 with both arm64 library paths. No full native build.
- `python3 -B -m unittest discover -s tests -p 'test_*.py'` ran 41 tests with 1 skip, zero failures, including synthetic verifier rejection tests. Reran actionlint, Bash syntax, YAML parse, Tauri schema, Swift syntax, rustfmt and diff whitespace checks successfully. Rechecked fork and Actions permissions, still unavailable (404).

### Playback validation after daee65e

- `NODE_OPTIONS=--max-old-space-size=6144 pnpm run build:ipados` succeeded again (2m 59s) with local entry, JS/CSS and WebKit media restrictions. Locked device type check passed without warnings. `NODE_OPTIONS=--max-old-space-size=6144 pnpm run typecheck` passed after the new UUID test and fix. Final Vite rebuild with the UUID change and then both Rust type checks scheduled.
- Added a test for WebViews without crypto.randomUUID. It failed with TypeError, then passed with the existing randomUuid helper. Both iPad and Android player files passed. Vite+ lint passed on 18 TS files. Initial format check flagged mpv.lock.json and use-player-media.ts. Formatted both.
- Applied the first three driver patches and scripts/ipados/mpv-resize.patch to a clean copy of the pinned mpv checkout. Verified stream/network.c still defaults to TLS verification on the chosen FFmpeg version. The driver patch disabling verification is now skipped. Added the Metal surface option to trigger mpv's external resize code as drawable bounds change.
- Added simulator-only PlaybackProbe.swift, Rust launch guard and scripts/ipados/smoke.sh fixture generation. `ffmpeg -hide_banner -loglevel error -y -f lavfi -i color=c=blue:s=160x96:r=24:d=2 -an -c:v mpeg4 -q:v 3 -pix_fmt yuv420p ../scratch/harbor-probe.mp4` and `ffprobe -v error -show_entries stream=codec_name,width,height,nb_frames ../scratch/harbor-probe.mp4` confirmed the local fixture contains 48 MPEG-4 frames at 160 by 96. No simulator playback exercised.
- Direct GitHub REST retry `gh api --method POST repos/HarborCommunity/Harbor/forks -f name=Harbor -F default_branch_only=true` also failed with 403 Resource not accessible by integration. The public upstream permits forks but denies push to this account. No Actions job queued.

### Resume verification after bbbb081

Read the log and confirmed feature/ipados at bbbb081. Final `NODE_OPTIONS=--max-old-space-size=6144 pnpm run build:ipados` passed in 2m 52s. Both final `DOCS_RS=1 CARGO_BUILD_JOBS=1 CARGO_PROFILE_DEV_DEBUG=0 cargo check --locked --target <triple>` checks passed in src-tauri/ipados for aarch64-apple-ios-sim (51.45s) and aarch64-apple-ios (40.40s). These are Linux type checks that bypass the Objective-C helper compilation. No Apple link or Swift type checking. Rechecked GitHub as moabd58, no accessible fork or Actions permissions (404), explicit create-fork API still 403.

- Ran `node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test --test-concurrency=2 tests/{app-*,css-rules,file-identity-compare,install-features-background-work,mpv-*,player-android-mpv,player-ipados,player-embedded-captions,player-*fullscreen*,rtl-*,startup-*,tauri-*,translated-windows,theme-harbor-phone-shell}.test.*` and all 31 files passed.
- Verified formatting on 29 files and lint on 18 TS files. The Vite+ loader warnings noted earlier remain. No lint findings.
- Found the driver rewrite originally matched the release-checksum download on line 796 of base.swift, unbalancing the generated Swift. Replaced the rewrite with scripts/ipados/mpvkit.patch, retaining minimum-version checks and preventing fallback to unverified archives. Added a Swift build of the patched driver before downloads. Moved IPHONEOS_DEPLOYMENT_TARGET after its build to preserve the driver's own SDK flags. `git apply --check`, application against a clean clone of bd682fe, Swift syntax parsing of both patched driver sources and generated 28-target package passed. Apple execution pending.

### Delivery recovery after 2ee2fd4

Added scripts/ipados/deliver.py for public fork creation, permission checks, branch-only push, matching run monitoring, failed log retrieval and verified artifact download using an authorized GitHub CLI session. It can also import an incremental bundle into a temporary repository. No remote changes without --publish. Added three synthetic archive tests for raw and wrapped downloads, checksum mismatch and simulator evidence. `python3 -B -m unittest discover -s tests -p 'test_*.py'` ran 44 with one skip and zero failures. A shallow local import of the test bundle using git fetch and git bundle verify resolved to 2ee2fd4. End-to-end Actions delivery remains blocked at repository permissions.

## Phase 7 — current handoff after 6db2741

**Incomplete.** Phase 1 is complete. The implementation for phases 2–6 is in the branch with open Apple acceptance gates. Phase 3 has no first IPA and phase 7 has no successful Actions run or artifact. There is no run URL, Apple build SHA, IPA checksum, file size, signing result, installation result or device test to report. The Apple project is generated on macOS from src-tauri/ipados/project.yml by scripts/ipados/build.sh. See [build, signing, installation, parity matrix and hardware checklist](docs/ipados.md). README.md links to the guide. Use `git log --oneline 7d7658c..HEAD` for the final documentation commit and `git diff --stat 7d7658c..HEAD` for all changed paths.

### Test commands and scope

The following commands reproduce the selected Node runs from the repository root. They overlap and cover 112 unique files, including the two player files rerun after fixing the UUID issue. The entire 2,228-file Node suite, production Android and TV builds, and all hardware tests remain unexecuted.

```bash
node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test --test-concurrency=1 tests/player-android-mpv.test.ts tests/phone-navigation.test.ts tests/player-resume-load.test.ts tests/mobile*.test.ts tests/player-initial-volume.test.ts tests/room-format-names.test.ts tests/subtitle-*.test.ts
node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test --test-concurrency=1 tests/player-ipados.test.ts tests/subtitle-{ass-native,sdh-filter,player-lifecycle}.test.ts tests/{account-secrets,secret-store-*,safe-fetch-*,settings-deep-links,theme-harbor-phone-shell,player-window-fullscreen,tizen-input}.test.ts
node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test --test-concurrency=1 tests/player-{ipados,android-mpv}.test.ts
node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs --test --test-concurrency=2 tests/{app-*,css-rules,file-identity-compare,install-features-background-work,mpv-*,player-android-mpv,player-ipados,player-embedded-captions,player-*fullscreen*,rtl-*,startup-*,tauri-*,translated-windows,theme-harbor-phone-shell}.test.*
python3 -B -m unittest discover -s tests -p 'test_*.py'
cargo test --locked --manifest-path harbor-core/Cargo.toml --all-targets
NODE_OPTIONS=--max-old-space-size=6144 pnpm run typecheck
NODE_OPTIONS=--max-old-space-size=6144 pnpm run build
NODE_OPTIONS=--max-old-space-size=6144 pnpm run build:ipados
for f in scripts/ipados/*.sh; do bash -n "$f" || exit; done
actionlint .github/workflows/ipados-ipa.yml
rustfmt --edition 2021 --config skip_children=true --check src-tauri/ipados/src/{native,lib}.rs src-tauri/ipados/build.rs
pnpm dlx --package=vite-plus@1.5.1 vp fmt --check $(git diff --name-only 7d7658c | grep -E '\.(tsx?|css|md|ya?ml|toml|json)$')
pnpm dlx --package=vite-plus@1.5.1 vp check --no-fmt $(git diff --name-only 7d7658c | grep -E '\.tsx?$')
git diff --check 7d7658c
```

Previously blocked local checks were `TAURI_CONFIG='{"bundle":{"externalBin":[],"resources":[]}}' cargo check --locked --manifest-path src-tauri/Cargo.toml` (GLib), `pnpm tauri:build:linux-system` (Capstan JDK), and normal `cargo check --locked --target aarch64-apple-ios` in src-tauri/ipados (Apple SDK). No changes to existing checks or TLS validation to evade those failures.

### Next action

1. Check `git status -sb`, `git log -1`, `gh api user --jq .login` and `gh api repos/moabd58/Harbor --jq .permissions`. If the same integration still cannot create a fork, use an authorized personal GitHub CLI session with fork, workflow write and Actions access. Do not push to upstream.
2. From this clean branch run `python3 scripts/ipados/deliver.py --owner moabd58 --publish --create-fork --enable-actions`. From the extracted recovery archive use `python3 deliver.py --owner moabd58 --bundle Harbor-iPadOS.bundle --publish --create-fork --enable-actions`. The command prints the exact SHA, waits for the matching push workflow, shows failed logs when possible, and checks the downloaded artifact and report on success. Do not publish releases.
3. If blocked, capture the failing step, URL and full error. Apply a targeted fix, test it and commit to feature/ipados. Run the helper again with the new commit. For a Mac build without GitHub use the commands in docs/ipados.md. Confirm actual native build, linkage, simulator startup and decoding before distributing an IPA. Record physical device tests separately.

### Delivery check at 07b2341

- `python3 -B scripts/ipados/deliver.py --owner moabd58 --bundle ../scratch/preflight.bundle` imported the earlier 2ee2fd4 snapshot using a fresh fetch of upstream base 7d7658c. The subsequent `git bundle create ../Harbor-iPadOS.bundle feature/ipados ^7d7658c`, `git bundle verify ../Harbor-iPadOS.bundle`, shallow import and `git fsck --connectivity-only` reproduced the documentation commit 07b234153e9333b69dcc26926e4692fe4a74bbe3. The source ZIP passed unzip -tq.
- Ran `python3 -B scripts/ipados/deliver.py --owner moabd58 --publish --create-fork --enable-actions` on the clean documentation commit. GitHub authenticated moabd58 and returned HTTP 403 Resource not accessible by integration at POST repos/HarborCommunity/Harbor/forks. No branch push or workflow run occurred. Requires a session permitted to create and administer the fork, or an existing writable moabd58/Harbor fork with Actions enabled. The continuation commands above still apply.
- Added the user-facing local network purpose string for configured home media servers and made a failed Tauri identifier configuration command fatal. Final source and recovery archives are generated outside the repository at the latest HEAD. Inspect the included COMMIT.txt or run `git rev-parse HEAD` for the exact exported commit. These files contain source and Git history only.

### IPA retry on 780a4cda77eb2d07335a75634783ebdc999ed39c

After resuming, verified the clean feature branch, checked the existing download checksums and reran `python3 -B scripts/ipados/deliver.py --owner moabd58 --publish --create-fork --enable-actions`. The authenticated GitHub account is moabd58. Upstream reported push=false, GET repos/moabd58/Harbor returned 404 and POST repos/HarborCommunity/Harbor/forks returned 403 Resource not accessible by integration. No workflow run exists for this attempt. The host is Linux with no xcodebuild or xcrun. No previous device app or IPA was found in /workspace.

`scripts/ipados/package.sh` failed at the missing device product. Added an explicit missing-app diagnostic and moved archive creation, verification and hashing into a temporary directory so failed candidates cannot appear at the final download path. The new missing-input regression failed on the original script, then passed. `bash -n scripts/ipados/package.sh` and `python3 -B -m unittest discover -s tests -p 'test_*.py'` passed with 45 tests, one skipped. A second package attempt explicitly reported missing iphoneos/Products/Harbor.app and left no IPA. Next step is still to obtain a writable fork with Actions available, then use the delivery command above.

### Authorized fork and first GitHub run

Confirmed moabd58/Harbor is a public fork of HarborCommunity/Harbor with push permission. The integration cannot read Actions administration settings (HTTP 403), but it can list workflows and runs. Ran `git remote add fork https://github.com/moabd58/Harbor.git` and `git push --set-upstream fork feature/ipados` at 471926dd6f77768994b588eaa48aeecc38aa72ae. Push succeeded and triggered [iPadOS run 53285735646](https://github.com/moabd58/Harbor/actions/runs/53285735646), job 165018626967. Earlier permission blockers are superseded. Use this existing fork and branch for follow-up pushes.

- Updated scripts/ipados/deliver.py to recognize an already active workflow via the workflow list before requesting admin-only settings. After a failing regression case, `python3 -B -m unittest discover -s tests -p 'test_*.py'` passed with 46 tests, one skipped. `python3 -B -c 'from scripts.ipados.deliver import check_fork; check_fork("moabd58/Harbor",False,False)'` succeeded on the actual fork. GitHub runner inventory still lists Xcode 26.3 and iPad simulators on macOS 15 ARM64.

### Runner capacity and native caching

The macos-15 job remained queued for over nine minutes with no runner, steps, annotations, pending deployments or billable time. The GitHub status API reported Actions operational. Runner images README lists macos-26 as the current macos-latest ARM64 image and images/macos/macos-26-arm64-Readme.md lists Xcode 26.3 (17C529) and iPad simulators. Target the explicit macos-26 pool using a separate concurrency group to preserve the earlier queue position. Split UI, native libraries, device and simulator into separate workflow steps. Save the verified mpv cache before compiling the app, so an app failure can reuse the expensive native build. scripts/ipados/build.sh retains the same local interface and calls the shared scripts/ipados/xcode.sh. Bash syntax, actionlint and git diff --check passed.

- `git push fork feature/ipados` succeeded at 684192580e91df8059487cdcbc98e0d6f2cf10f9, triggering [macOS 26 run 53286738532](https://github.com/moabd58/Harbor/actions/runs/53286738532) with job 165021800932. Waiting on both hosted runner queues. No job cancelled.

### Hosted ARM64 capacity

Run 53285735646 concluded failure after 15 minutes, with job 165018626967 cancelled by GitHub before any step started. `gh api repos/moabd58/Harbor/check-runs/165018626967/annotations` reported “The job was not acquired by Runner of type hosted even after multiple attempts” and “Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.” Artifact count zero. No compiler logs exist. The second ARM64 run remained queued.

Confirmed the standard macos-15-intel runner image includes Xcode 26.3 (17C529) and iPad simulators. Added an explicitly selected fallback host for capacity outages. Apple Silicon remains the default. The fallback cross-compiles aarch64-apple-ios for device and uses x86_64-apple-ios for a runnable simulator. Device architecture and Mach-O platform gates remain mandatory, including a new rejection test for an Intel device executable. No larger paid runner requested.

- `../scratch/actionlint .github/workflows/ipados-ipa.yml`, Vite+ fmt, `bash -n scripts/ipados/xcode.sh`, git diff --check and Python discovery passed (47 tests, one skipped). Pushed b0ef9e5228c4a16938b39be125653df9b467e523 via `git push fork feature/ipados` for [run 53287480770](https://github.com/moabd58/Harbor/actions/runs/53287480770), job 165024123265 on macos-15-intel.

- Run 53286738532 also concluded failure after 15 minutes. Job 165021800932 never received a macos-26 runner. Its check annotations repeated the ARM64 capacity messages from run 53285735646. Run 53287480770 acquired an Intel Mac runner and completed checkout. Monitor with `gh api repos/moabd58/Harbor/actions/runs/53287480770/jobs`.

### Host tooling

Run 53287480770 remained in Check Apple toolchain for over ten minutes. Several Homebrew formulae lack Intel macOS 15 bottles. Replaced source installs for CI with verified universal XcodeGen 2.49.1 and glslang 16.7.0, plus hashed Meson 1.13.1 and imageio-ffmpeg 0.6.0 wheels in a private environment. The host FFmpeg executable only creates the test fixture. MPVKit now inherits the selected Xcode and tool paths. Omitted the driver's unused SDL and NASM installs for iOS. The device still builds FFmpeg from source. Updated scripts/ipados/host-tools.sh, scripts/ipados/mpvkit.patch, the workflow and docs/ipados.md.

Checked downloaded archives with sha256sum and file, verified both tool binaries include arm64 and x86_64 and checked wheel hashes against PyPI. Applied the patch to a fresh clone of the pinned driver using git apply and checked the Swift files with node ../scratch/parse.cjs. Both parsed. Ran bash syntax checks, actionlint and git diff --check. Try the updated build on Apple Silicon in parallel with the remaining Intel run.

- Pushed c00524cc9d3ca60888580df17c40ea760b644d65 with git push fork feature/ipados. [Run 53289191041](https://github.com/moabd58/Harbor/actions/runs/53289191041), job 165029484067, queued for macos-26. The older Intel run was still installing Homebrew tools 14 minutes after checkout.
- Added an extraction test to tests/test_ipados.py, observed the expected missing-function failure, and restricted scripts/ipados/mpv.py to iOS and simulator support libraries. Tested against the checksum-verified libunibreak release. It retained exactly the device arm64 and simulator arm64 and x86_64 libraries. Ran python3 -B -m unittest discover -s tests -p 'test_*.py' (48 tests, one skipped). Report free space before and after the native step, cap verified host setup at 10 minutes and group CI by the actual runner label, leaving the earlier jobs undisturbed. Exercise the pinned tools on Intel too, as the ARM64 queue remains affected.

- Pushed 29f27edf43ac5163802efb1c8f396c397da61f42 with git push fork feature/ipados. GitHub assigned a macos-15-intel host to [run 53289495126](https://github.com/moabd58/Harbor/actions/runs/53289495126), job 165030464859. Checkout succeeded.

- The replacement Intel run passed Xcode and host tool setup, pnpm setup and frozen install. With this confirmed, cancelled only the obsolete Homebrew run via gh api --method POST repos/moabd58/Harbor/actions/runs/53287480770/cancel. Job 165024123265 logs confirm it was still compiling Meson's dependencies from source (readline, SQLite and xz). No artifact from that superseded run.

### Rust distribution DNS failure

[Run 53289495126](https://github.com/moabd58/Harbor/actions/runs/53289495126) failed during Install Rust. Job 165030464859 logs show XcodeGen and glslang checksums passed, pnpm install --frozen-lockfile and pnpm run typecheck succeeded, then rustup could not resolve static.rust-lang.org. No native compile or IPA. Verified the official channel manifest exists with curl -fsSL --retry 2 https://static.rust-lang.org/dist/channel-rust-1.101.0.toml.sha256. Moved Rust before the longer frontend checks and added bounded rustup retries to .github/workflows/ipados-ipa.yml. Failure after four attempts still stops the build.

- Actionlint, Vite+ fmt and git diff --check passed. The official Rust 1.101.0 manifest lists both Mac compilers and all three targeted iOS standard libraries as available. Pushed 0a71f4f310fc91439ca3d4108d3ea6a43acf308b with git push fork feature/ipados. [Run 53290303243](https://github.com/moabd58/Harbor/actions/runs/53290303243) started on macos-15-intel, job 165032980511.

- Run 53290303243 passed Rust installation and frozen package install. [Run 53289191041](https://github.com/moabd58/Harbor/actions/runs/53289191041) ended in failure after 15 minutes. Its macos-26 job 165029484067 never ran. Confirmed via gh api repos/moabd58/Harbor/check-runs/165029484067/annotations that GitHub again reported hosted macOS ARM64 capacity constraints. Continue using the active Intel build for ARM64 iOS.

- Run 53290303243 passed pnpm run typecheck and pnpm run build:ipados on the hosted Mac. The job entered python3 scripts/ipados/mpv.py with no existing iOS library cache.

### MoltenVK archive layout

Run 53290303243 failed at the FFmpeg configure stage. The job log reported “Package 'vulkan', required by 'libplacebo', not found” for arm64 iOS. The unzip log showed lib/MoltenVK.xcframework was excluded. MPVKit's BuildVulkan reads this nested archive structure rather than lib/ios/thin. Added a failing case in tests/test_ipados.py and adjusted scripts/ipados/mpv.py to keep ios-arm64 and ios-arm64_x86_64-simulator in an XCFramework, retaining the other driver path handling. Changed workflow step order to get native failure logs earlier and save a successful native cache before the UI build.

- Ran python3 -B -m unittest discover -s tests -p 'test_*.py' (49 tests, one skipped). Downloaded and verified the exact pinned vulkan, libplacebo, libdovi, libshaderc and lcms2 releases. Ran PYTHONPATH=$PWD python3 -B ../scratch/validate-molten.py against all five. Confirmed both MoltenVK library files exist and pkg-config --exists --print-errors 'libplacebo >= 7.351.0' resolves libplacebo 7.387.0 and Vulkan 1.4.357 for device arm64 and simulator arm64 and x86_64. This checks the package metadata, not Apple linkage.

- Actionlint, Vite+ fmt and git diff --check passed. Pushed df1a1594c4ce7c12182d65635779af6481fe12c4 with git push fork feature/ipados. [Run 53291854121](https://github.com/moabd58/Harbor/actions/runs/53291854121), job 165037872334, started with the corrected native extraction on a fresh Mac.

- **First confirmed native library build.** Run 53291854121 passed Cross-compile and verify libmpv and FFmpeg and actions/cache/save@v6. The mpv.py checks covered the eight local XCFrameworks, iOS and simulator variants, ARM64 lipo and archive member platform metadata. gh api repos/moabd58/Harbor/actions/caches reported a 24,635,975-byte native cache for Xcode build 17C529, SDKs 26.2 and the Intel Mac host. This verifies library generation only. App link, device IPA and simulator playback are separate gates.

- **First successful ARM64 device application build.** At df1a1594c4ce7c12182d65635779af6481fe12c4, job 165037872334 passed frozen install, typecheck, frontend production build and scripts/ipados/xcode.sh iphoneos. Device step ran 12:07:32 to 12:26:55 UTC. This includes cargo build --release --locked, XcodeGen, xcodebuild for Release iphoneos arm64 with code signing disabled and the Harbor.app executable existence check. Simulator and archive validation still pending.

### Static framework metadata

Run 53291854121 successfully compiled and linked the simulator app as well as the ARM64 device app. Simulator verification passed the family, minimum OS, SDK, executable and asset catalog checks, then rejected Frameworks/Libswresample.framework as an unexpected sidecar. GitHub job 165037872334 logs show Xcode 26 copied 27 static framework wrappers with builtin-copy -remove-static-executable. Packaging, smoke and upload did not run.

- Added scripts/ipados/clean_frameworks.py after linking in xcode.sh. It permits cleanup of empty or Info.plist-only directories for the generated MPVKit binary target names and refuses unexpected resources, executables and symlinks. The independent verifier still rejects any remaining frameworks and non-system dynamic links. Added tests/test_ipados.py cases and saw the missing import fail before implementation. After the fix, python3 -B -m unittest discover -s tests -p 'test_*.py' passed 51 tests with one skipped. Bash syntax, actionlint and git diff --check passed. Save the Cargo cache immediately after compilation in .github/workflows/ipados-ipa.yml and report the launch and decode test separately.
