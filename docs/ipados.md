# Harbor for iPadOS

**Experimental source port for ARM64 iPads running iPadOS 17.0 or newer.** The macOS build, simulator launch, IPA, signing and physical playback have yet to be verified. No release is available from this work. See [the implementation log](../IPADOS_PROGRESS.md) for the last completed check and exact resume steps.

## Build locally

Use Apple Silicon, Xcode with iPhoneOS and iPhoneSimulator SDKs and an available iPad simulator, Homebrew, Git, Python 3, Node 24, pnpm 11.9.0 and rustup. The workflow selects Xcode 26.3 from the macOS 15 ARM64 image. Check the [runner inventory](https://github.com/actions/runner-images) before changing images. Use a normal case-insensitive macOS volume, a path without spaces, and enough free space for two SDK builds, native source checkouts and SwiftPM downloads.

Run from the repository root with a clean working tree. Adjust DEVELOPER_DIR to your installation. No Apple team, profile or certificate is needed to run the unsigned pipeline.

```sh
export DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
xcodebuild -version
xcodebuild -showsdks
xcrun simctl list devices available
brew install ffmpeg xcodegen autoconf automake libtool ninja rename meson nasm sdl2 glslang pkgconf wget
rustup toolchain install 1.101.0 --profile minimal --target aarch64-apple-ios,aarch64-apple-ios-sim
export RUSTUP_TOOLCHAIN=1.101.0
export NODE_OPTIONS=--max-old-space-size=8192
npm install --global pnpm@11.9.0
pnpm install --frozen-lockfile
pnpm run typecheck
scripts/ipados/build.sh iphonesimulator iphoneos
python3 scripts/ipados/verify.py src-tauri/ipados/build/iphonesimulator/Products/Harbor.app IOSSIMULATOR
scripts/ipados/package.sh
scripts/ipados/smoke.sh
(cd src-tauri/ipados/build && shasum -a 256 -c Harbor-iPadOS-unsigned.ipa.sha256)
```

- `pnpm run build:ipados` builds just the local UI. Vite selects `src/main-ipados.ts`, targets Safari 17 and imports the real React application. Tauri embeds `dist-ipados` in the Rust static library. No web server is required at launch.
- `CONFIGURATION=Debug scripts/ipados/build.sh iphonesimulator` builds a development shell. Rust and bundled assets stay optimized. Use `scripts/ipados/build.sh iphoneos` for just a device product. Generated files live in `src-tauri/ipados`, including `Harbor.xcodeproj`, the asset catalog, Info.plist and `build/<sdk>/Products/Harbor.app`. The source project is [project.yml](../src-tauri/ipados/project.yml). Edit that spec and rerun the script after frontend, Rust, native or configuration changes. Xcode alone will reuse previously built Rust code and embedded assets.
- Set `BUNDLE_ID` before building to change the default `app.harbor.ipados`. Use the same identifier in Tauri, Xcode and provisioning. `APPLE_TEAM` passes through to Xcode. These values do not turn signing on. The IPA script packages the **device** product. Always rebuild Release before packaging.
- To inspect the native dependency phase alone run `python3 scripts/ipados/mpv.py` on macOS. Move the generated `src-tauri/ipados/native` directory out of the checkout for a cold rebuild. The build uses [pinned versions and hashes](../scripts/ipados/mpv.lock.json), with no need for the desktop setup script, preinstalled mpv or a Java runtime.

## Architecture and boundaries

The isolated Tauri 2 crate in `src-tauri/ipados` reuses Harbor's Rust command implementations and harbor-core. This keeps desktop and Android dependencies, process launchers and bundled tools out of the iOS dependency graph. The locked Tauri CLI comes from pnpm. The manual XcodeGen build uses Cargo's Tauri mobile entry point directly to keep signing and product discovery explicit. Tauri owns app startup and the WebView. Swift handles the rendering layer and OS services through a C interface. Work that can block runs off the main thread.

- The React player reuses the mobile session IDs, property snapshots, initial track choices and stale-event guard. The iPad main player always selects libmpv. The iPad document restricts WebKit media and embedded frames, so auxiliary web players and embedded sites are unavailable. No AVPlayer fallback exists.
- A serial queue owns libmpv and coalesces wakeups. A CAMetalLayer sits behind the transparent WebView. The mpv GPU context requests MoltenVK and VideoToolbox. Time updates are limited to roughly four per second during steady playback. The demuxer has 64 MiB forward and 16 MiB back limits. These settings describe configuration only. No measured performance or codec claims are available.
- Remote input is limited to HTTP(S). Use HTTPS. The player requires TLS verification with a CA bundle exported from the build Mac's system roots. Rebuild to refresh it. There is no blanket ATS override. The local network usage description covers connections to user-configured media servers. No Bonjour discovery or multicast entitlement is requested. The header allowlist is User-Agent, Referer, Origin and Accept-Language. Cookie or Authorization dependent streams may fail. Treat user-supplied sources as untrusted and use only authorized media.
- Library's local action requests a movie through Files without a bulk import. Only an opaque session token and display name reach React. The native side resolves the current selection and releases security scope on stop. Reselect files after relaunch. The detail share action opens a native popover. Harbor and Stremio URL schemes are registered. Check callbacks on cold and warm launch.
- The existing secrets IPC uses a device-only Keychain item accessible while unlocked. Losing the provisioning identity or changing bundle ID can change access. Existing frontend caches, including the upstream synchronous Stremio session mirror, are outside this Keychain adapter. Settings and user history use the shared sandbox store. Do not assume that every token has migrated to Keychain.
- The app advertises all four iPad orientations. The sidebar shell uses the shared 960 by 560 CSS pixel breakpoint. Smaller windows use compact navigation. Both keep touch player controls. Safe areas, leading-edge back, RTL direction, reduced motion and focus styling are iPad-specific. Only the main window is supported.

## Native sources and redistribution

[MPVKit](https://github.com/mpvkit/MPVKit) at the locked revision supplies the build driver, patches, Apple cross files and SwiftPM linker settings. The script checks out mpv v0.42.0 and FFmpeg n9.1 by commit, applies driver patches except the TLS-disable change, adds the Metal resize option in `mpv-resize.patch` and calls the non-GPL build with platform=ios, including the simulator. LuaJIT and Samba are omitted. Eight locally built XCFrameworks cover mpv and FFmpeg. Support libraries such as MoltenVK, libass, dav1d, libplacebo and TLS dependencies use the driver's release archives. The preparation step checks SHA-256 and SwiftPM checks the companion binary targets against the pinned package manifest. These supporting libraries are prebuilt dependencies. Do not replace them with libraries from Homebrew on the host.

Harbor retains its MIT license. The bundled libraries have separate terms. The build copies the native lock file, MPVKit LGPL and available mpv and FFmpeg copyright and license files into the app's Licenses folder. Review actual configure logs, support-library notices and applicable patent or codec restrictions before distribution. Preserve source revisions, patches, build instructions, complete license texts and corresponding source or relinkable materials for statically linked LGPL components. Verify recipients can rebuild, relink and sign a modified version. The build has not undergone a distribution compliance audit. Do not assume TestFlight or App Store terms satisfy these obligations.

## Resume delivery with GitHub CLI

The [delivery helper](../scripts/ipados/deliver.py) requires Python 3.9+, Git and a GitHub CLI login with permission to create and write the public fork, push workflow changes, manage Actions on that fork and read runs. Use your own authorized CLI session. Keep credentials outside the repository. No Mac is needed at the CLI, as GitHub supplies the Mac runner.

Run from a clean `feature/ipados` checkout. The first command checks the commit without publishing. The second command permits the script to create the public fork under the authenticated owner if absent, enable Actions there if disabled, and push the committed branch. It refuses the upstream repository, other users' forks, private repositories and non-fork destinations. It never force-pushes. Omit the create or enable flag if that operation isn't needed.

```sh
python3 scripts/ipados/deliver.py --owner moabd58
python3 scripts/ipados/deliver.py --owner moabd58 --publish --create-fork --enable-actions
```

For the small recovery archive, extract it and run `python3 deliver.py --owner moabd58 --bundle Harbor-iPadOS.bundle --publish --create-fork --enable-actions` from the extracted directory. It fetches just the required base revision from HarborCommunity/Harbor into a temporary repository and imports the commits. Check the archive's SHA-256 before use. A source ZIP without Git history cannot be pushed by itself.

The helper follows the push run for the exact commit, requests failed logs if available and exits on failure. A successful run must have a matching checksum and report for the Apple platform, CPU architecture, static symbols and simulator decode. The helper writes the IPA and evidence under `Harbor-build-<run>-<attempt>` in the working directory. Keep this directory out of commits. Fix failures on the same branch, commit, and run the helper from the checkout again. An unchanged push can only retrieve an existing run.

## GitHub Actions and verification

Enable Actions in a writable fork and push `feature/ipados`. The [workflow](../.github/workflows/ipados-ipa.yml) also runs on pull requests. Manual dispatch becomes available once the workflow exists on the repository's default branch. Set repository variable `IPADOS_BUNDLE_ID` for a custom identifier. No release is published. Keep signing secrets out of PR workflows.

```sh
git push -u fork feature/ipados
gh run list -R moabd58/Harbor --branch feature/ipados --commit "$(git rev-parse HEAD)" --json databaseId,workflowName,url,status,conclusion
# Set RUN_ID to the Harbor iPadOS run shown above.
gh run watch "$RUN_ID" -R moabd58/Harbor --exit-status
gh run view "$RUN_ID" -R moabd58/Harbor --log-failed
```

A successful run should offer **Harbor-iPadOS-unsigned.ipa** as a single file and **Harbor-iPadOS-verification** as a separate archive for 30 days. Extract the verification archive alongside the IPA, then run `shasum -a 256 -c Harbor-iPadOS-unsigned.ipa.sha256` and `unzip -tq Harbor-iPadOS-unsigned.ipa`. Record the exact run URL, commit, size and checksum in the implementation log.

The workflow checks arm64 and the Apple SDKs, caches Cargo and native products by toolchain and inputs, then builds simulator and device with code signing disabled. The packager uses a fresh temporary Payload directory, ditto and zip. It unpacks the IPA again to inspect the actual delivered app. Checks cover plist, iPad family, executable, iOS LC_BUILD_VERSION, 17.0 minimum, system dynamic links, linked mpv and FFmpeg symbols, unexpected binaries, asset catalog, CA bundle, lock file and embedded React entry and chunks. The simulator check separately expects IOSSIMULATOR. Host FFmpeg generates a silent 160 by 96 MPEG-4 test clip in the simulator's data container. No FFmpeg executable ships in Harbor. The launch probe applies a local ad hoc signature only to that simulator copy and waits for a visible React root and a nonzero libmpv client API version. A simulator-only libmpv instance must report playback restart and the decoded frame dimensions with null output. This tests software decoding without a Metal display. Real presentation, sound, device provisioning and installation require separate tests.

## Signing and installation

**An unsigned IPA cannot be installed directly on an iPad.** Preserve the original checksum. Re-signing changes it. Use a trusted computer, Apple account, matching App ID and authorized devices. Enable Developer Mode for local development or sideloading when required. The app requests no special background, iCloud, shared Keychain or app group entitlements.

- **Xcode**. Build locally first. Open `src-tauri/ipados/Harbor.xcodeproj`, select Harbor and your connected, trusted iPad. Set Signing & Capabilities to automatic signing, choose a team and use a unique identifier matching `BUNDLE_ID`. Run from Xcode. A free Personal Team can provision supported capabilities for limited periods, typically seven days. Renew the build before expiry. Device signing needs the private key, development certificate and matching provisioning profile.
- **TestFlight**. Enroll in the paid Apple Developer Program, register an explicit App ID, create the App Store Connect app and agree to current distribution terms. Build with that identifier, select a generic iOS device, increment the build number and archive a distribution build in Xcode. Use Organizer to validate and upload it, complete compliance information and add testers after processing and any required beta review. Use TestFlight on the iPad. A personal or ad hoc signature cannot be uploaded as an App Store build.
- **AltStore Classic**. Install AltServer from its official distribution, pair the iPad with the Mac or PC, then use AltServer to install AltStore. Import the verified IPA from Files in My Apps using the add button. Let AltStore generate the account's provisioning and re-sign the app. Trust the profile if prompted. Refresh with AltServer reachable before personal provisioning expires. Free account app and identifier limits apply.
- **Sideloadly**. Install the official desktop tool, connect and trust the iPad, select the device and verified IPA, sign in directly in the tool and start signing. Use a unique identifier and a compatible provisioning mode. Approve developer trust if required. Re-sign on expiry. A changed identifier can break callbacks or access to previous data. Never put account passwords in build scripts or workflow logs.

The optional workflow job runs only on manual dispatch with `sign` enabled after unsigned verification. Configure `APPLE_CERT_P12_BASE64` (certificate and private key), `APPLE_CERT_PASSWORD` and `APPLE_PROVISIONING_PROFILE_BASE64` as repository secrets, using a trusted branch. Use a non-expired explicit profile for the same bundle ID and certificate. Development and ad hoc distribution profiles must list the target device. Missing secrets skip signing. The ephemeral job imports into a temporary keychain, signs a separate copy and runs codesign verification. The output is **Harbor-iPadOS-signed.ipa**. This step does not perform App Store distribution, validate device eligibility or install the app.

## Feature parity

Desktop and Android columns describe the reference implementations in this checkout, including optional modules. Android refers to the installed phone/tablet app unless specified. Reference availability can depend on the build, service or account. The iPad column applies to the named behavior only. No iPad runtime feature is classified as verified by a Linux build or a mock.

| Feature                                                     | Desktop                  | Android                  | iPadOS status                               | Evidence and limits                                                                                                                                        |
| ----------------------------------------------------------- | ------------------------ | ------------------------ | ------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Local React production bundle                               | Vite                     | Mobile entry             | Implemented and verified                    | Built iPad frontend on Linux. Native embedding awaits Apple binary inspection.                                                                             |
| Startup and navigation                                      | Desktop shell            | Responsive shell         | Implemented but runtime testing unavailable | Shared app, early event registration, visible-root simulator probe pending                                                                                 |
| Home, movies, series, anime, Cinemeta, TMDB                 | Shared catalogs          | Shared catalogs          | Implemented but runtime testing unavailable | Shared React data and views. Check online catalogs and optional TMDB key.                                                                                  |
| Search, filters and ranking                                 | React and Rust           | Shared pipeline          | Implemented but runtime testing unavailable | Mobile search tests and core tests on Linux. Confirm service responses in app.                                                                             |
| Stremio addon installation, management and stream discovery | Shared addons            | Shared addons            | Partially implemented                       | Existing store, fetch, URL handlers and ranking. Embedded configuration pages, challenge solvers and some network policies differ.                         |
| Debrid and home-server streams                              | Provider integrations    | Provider integrations    | Partially implemented                       | Test authorized direct URLs. Cookie, bearer, LAN or redirect requirements may prevent playback.                                                            |
| History, Continue Watching, watchlists and favorites        | Shared                   | Shared                   | Implemented but runtime testing unavailable | Existing player snapshot, user store and syncing. Check relaunch and account conflicts.                                                                    |
| Profiles, account sync and Trakt                            | Shared and OAuth         | Shared and OAuth         | Partially implemented                       | Test login, refresh, revoke and logout. Loopback auth can suspend during app switching.                                                                    |
| Keychain and preferences                                    | Existing stores          | Existing stores          | Partially implemented                       | Rust IPC and native item for secrets, settings and user data reuse. Frontend mirrors remain. Test on provisioned hardware.                                 |
| Themes, localization, Arabic and RTL                        | Shared                   | Shared                   | Implemented but runtime testing unavailable | Directional edge-swipe tests passed. Verify translations, light/dark styles and layout mirroring visually.                                                 |
| IPTV, live channels and EPG                                 | Shared                   | Shared                   | Partially implemented                       | Existing schedules and single-stream player. Test live seek windows and reconnect.                                                                         |
| Watch parties                                               | Shared                   | Shared                   | Partially implemented                       | Shared UI and sync paths. Check simultaneous sessions, background and seek recovery.                                                                       |
| Manga and ebooks                                            | Optional readers         | Build dependent          | Partially implemented                       | Shared readers included. Native imports, provider extensions and iframe content need separate work.                                                        |
| Library Local and Files                                     | Filesystem               | Mobile picker            | Partially implemented                       | In-place picker and session token. No persistent bookmarks, library scan or directory import.                                                              |
| Detail link sharing and callbacks                           | Clipboard and deep links | Mobile links             | Implemented but runtime testing unavailable | Native share popover, custom schemes. Check cancellation and external open.                                                                                |
| Back gesture direction and distance                         | Navigation stack         | Mobile back              | Implemented and verified                    | Node threshold and RTL tests only. Test real gestures separately.                                                                                          |
| Adaptive sidebar, rotation, split view, Stage Manager       | Resizable windows        | Tablet breakpoint        | Implemented but runtime testing unavailable | Shared shell tests passed. Check safe areas, rotation and player bounds on iPad.                                                                           |
| Touch, trackpad, keyboard, Pencil, VoiceOver                | Keyboard and pointer     | Touch                    | Partially implemented                       | Shared controls, focus, touch sizing and reduced motion. No custom Pencil actions. Audit labels, contrast and reading order.                               |
| Native libmpv playback                                      | Embedded or external     | Embedded                 | Implemented but runtime testing unavailable | Source driver, static linkage spec, Metal surface and event bridge. Requires compilation and real video test.                                              |
| MP4, MKV, HLS, H.264, HEVC, VP9 and AV1                     | Build dependent          | Build dependent          | Partially implemented                       | FFmpeg configuration and libmpv path only. Test each combination with known licensed samples.                                                              |
| VideoToolbox, software fallback, 4K and HDR                 | Platform dependent       | Device dependent         | Partially implemented                       | Hardware decoding requested. No verified hardware path, 4K result, HDR display handling or tone mapping.                                                   |
| Seek, resume, rate, buffer, audio tracks, mute and errors   | Player bridge            | Session bridge           | Implemented but runtime testing unavailable | JS tests for session, resume and seek. Test native selection, live buffers, stale events, invalid URLs and recovery.                                       |
| Embedded and external subtitles, sync and styles            | Shared and native        | Shared and native        | Partially implemented                       | Track list, HTTP(S) external subtitles, delay, visibility and restricted styles. Test SRT, ASS, SSA, VTT, font fallback and RTL. No local subtitle picker. |
| Full-window video and system controls                       | Window controls          | Native surface           | Partially implemented                       | Layer follows WebView, media session play/pause and Now Playing. Check resize, controls and system chrome.                                                 |
| Audio interruptions, output changes and lifecycle           | Platform specific        | Mobile lifecycle         | Partially implemented                       | Pauses on interruption or removed output. Background disables video, foreground restores it. Resume manually. Test headphones and repeated suspension.     |
| PiP, explicit AirPlay video and background audio            | Platform dependent       | PiP where available      | Not yet implemented                         | Metal output needs a separate timed sample-buffer presentation path for PiP. No video route integration or background mode.                                |
| Multiview, embedded trailers, casting and screenshots       | Build dependent          | Build dependent          | Not yet implemented                         | Single mpv surface only. No alternate WebKit media engine, external cast bridge or capture API.                                                            |
| Downloads, transcoding, DVR and torrent sidecars            | Build dependent          | Limited                  | Blocked by platform limitations             | Existing desktop workflows require executables. No in-process replacement included.                                                                        |
| Optional games, music and native plugin modules             | Optional                 | Build dependent          | Not yet implemented                         | Disabled by install feature query. No executable plugin loader or music backup restore.                                                                    |
| Desktop updater, tray, window controls and Discord IPC      | Native                   | Unavailable or different | Not applicable                              | Excluded from the native target. Use OS installation and app switching.                                                                                    |
| Performance and memory                                      | Existing caches          | Mobile limits            | Partially implemented                       | Bounded demuxer, shared thumbnails, coalesced events and explicit teardown. No Instruments or energy results.                                              |

## Test report and acceptance procedure

See [IPADOS_PROGRESS.md](../IPADOS_PROGRESS.md) for commands, counts, known environment failures and the revision history. Linux validation covers the browser bundle, selected regression tests, Rust type analysis without native linking, script syntax and synthetic rejection cases. Full Node suite, production Android and TV binaries, Swift type checking, actual Apple builds, real archive verification, device provisioning and installation remain outstanding.

1. Run the workflow from cold caches and repeat with caches. Confirm the exact commit, successful simulator and device steps, artifact size and checksum. Check that the app starts offline without a web server. Look for startup exceptions and failed IPC in Xcode.
2. On a small and a large iPad, check portrait, both landscape directions, split sizes around 960 by 560, Stage Manager resizing and safe areas. Exercise search, filters, addon install/remove, keyboard navigation, touch, pointer, VoiceOver rotor, reduced motion, English and Arabic.
3. Use a test account and services you control. Check welcome flow, OAuth callbacks, relaunch while offline, sync, credentials, saved progress, privacy preferences, sharing, logout, cancellation and invalid deep links.
4. Use Files and an HTTPS test server with authorized media. Record each container, codec, resolution, actual decoder, audio route and subtitle type. Exercise pause, buffering, track changes, scrubbing, rate, next episode, interruption, route loss, screen lock, reconnect and error recovery. Check that an invalid TLS certificate fails. Test also on iPadOS 17.
5. Profile sustained playback and repeated opens, rotations, app switches and teardown with Instruments. Track memory, GPU time, thermal state and energy. Record failures and the hardware and OS used. Keep simulator results separate from real device results.
