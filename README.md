# Miniport

An iPhone development workspace built from LiveContainer's open-source native app loader. Paste a storage-backed code, a manifest URL, or a GitHub repository; save projects; preview Crepus natively; import compiled iPhone apps into the Apps library; connect a compatible Expo runtime to its development server.

**Acknowledgements:** Miniport is an **AGPL-3.0 derivative of [LiveContainer](https://github.com/LiveContainer/LiveContainer)**, not a new clean-room loader. Thanks to its maintainers and contributors for the native loading, signing, container, and upstream UI infrastructure. It also uses [litehook](litehook/LICENSE) (MIT, Lars Fröder) and reference SwiftUI renderer code from [Crepuscularity](https://github.com/Tschk/crepuscularity) (ISC, The Software Company of Hong Kong & Contributors; [provenance and full notice](THIRD_PARTY_CREPUS.md)). See [Source, acknowledgements, and licenses](#source-acknowledgements-and-licenses) for additional inherited components and notices.

**This branch is a sideloaded developer host. It is not a TestFlight release.** The native IPA loader uses LiveContainer's private API and signing machinery. Native guests are trusted code in one iOS sandbox: separate data containers are organizational isolation, not a security boundary. Their system permissions are host-wide. Miniport's per-project widget sharing switch controls only the host's exported widget data. Do not import untrusted IPAs.

## Build on your Mac

Open `LiveContainer.xcodeproj`, select the **Miniport** scheme, and build. Xcode 27 and an installed iOS simulator runtime are used for local verification. The Miniport workspace and widgets require iOS 17+. Upstream loader code retains its existing lower deployment target.

```sh
xcodebuild -project LiveContainer.xcodeproj -scheme Miniport \
  -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath .amp/in/SimulatorBuild CODE_SIGNING_ALLOWED=NO build
swift test --scratch-path .amp/in/core-build
```

For a device, select your own signing team in `xcconfigs/Global.xcconfig`; register the host and its extension bundle IDs and `group.com.undivisible.miniport` App Group. Follow the [upstream sideloading and certificate setup](https://livecontainer.github.io/docs/installation). Keep the app extensions when sideloading. Guest apps may need re-signing with the host's development certificate or an upstream-supported JIT setup. An unsigned build is not an installable, working device release. Guest compatibility depends on iOS, entitlements, architecture, and the app; successful compilation does not prove an IPA launches on hardware.

On iOS 26 and later, the bootstrap requires JITLess setup. Signing and installing the host does not configure its on-device guest signer. In LiveContainer settings, use **Import Certificate from SideStore** or **Import Certificate**, as appropriate for your installation, and follow the upstream setup instructions. Import only signing material that you own or are authorized to use, and only into a host and device you trust. Certificate setup can place a signing private key on the phone; native guests share the host's sandbox, so do not treat signing material there as isolated from guest code.

The checked-in Xcode project already includes the widget and UI-test targets. `Tools/configure-xcode.rb` regenerates those additions using the installed `xcodeproj` Ruby gem if you deliberately rebase onto a new upstream project. Git remains canonical; build products and keys are excluded.

## A code points to a manifest

Miniport supports these inputs:

| Input | Resolved source |
| --- | --- |
| `PACK24` with registry `https://storage.example/apps` | `https://storage.example/apps/PACK24.json` |
| `https://storage.example/apps/pack.json` | That manifest |
| `github:owner/repo` | `https://raw.githubusercontent.com/owner/repo/HEAD/miniport.json` (the default branch) |
| `github:owner/repo@COMMIT` | `miniport.json` at that ref; prefer a commit for reproducibility |
| `https://github.com/owner/repo` | The repository's root manifest |

An object store can serve the JSON directly, or a database-backed HTTPS endpoint can return the same JSON. There is no hard-coded cloud provider, database credential, or registry service. A private GitHub repository needs an accessible manifest endpoint; Miniport does not inject your Mac's GitHub credentials into an iPhone. Do not put tokens in manifests or URLs.

Resolution shows the runtime and endpoints before saving. A repository is a distribution pointer, not a compiler. HTTPS is the default; local plain HTTP requires the explicit development switch. Only trusted sources should be added. Saving a manifest never executes repository scripts.

Saved projects retain the concrete manifest URL. Changing the code registry does not redirect an existing project's refresh or transfer its widget grant. Replacing a project from a different source requires widget reauthorization; legacy short-code saves must be refreshed and saved before widgets can be enabled again.

```json
{
  "version": 1,
  "id": "my-ios-app",
  "name": "My iPhone App",
  "runtime": "ipa",
  "artifact": "https://storage.example/releases/my-app-12.ipa",
  "bundleIdentifier": "com.example.myapp",
  "widget": {
    "title": "My app",
    "subtitle": "Latest project snapshot",
    "value": "12",
    "unit": "items"
  }
}
```

`version` identifies manifest schema 1. Runtime is `ipa`, `expo`, `crepus`, or `web`. The optional `sha256` field is package metadata, not a publisher signature. HTTPS does not establish that an IPA is safe. Do not confuse a hash with signed-content verification.

## Expo, Swift, and Crepus take different paths

| Project | How Miniport runs it | Limit |
| --- | --- | --- |
| Swift / SwiftUI / UIKit | Build an arm64 iPhone IPA on your Mac, publish it, then use **Import IPA into Apps** | No Swift compiler on the phone; App Store-encrypted IPAs and unavailable entitlements are not made compatible |
| Expo / React Native | Import a compatible Expo Go or custom development-build IPA; set `runtime: "expo"`, its `bundleIdentifier`, and an `exp://` or development-client `devURL`; choose **Open in Expo runtime** | Miniport does not bundle React Native or provide every native module; SDK/runtime versions must match |
| Crepus native IR | Serve reference-shell View IR v3 JSON and set `runtime: "crepus"`, `devURL`; choose **Open native Crepus preview** | Six reference node kinds only; current compiler IR v7 and Rust callbacks are not supported by this preview |
| Compiled Crepus / Aurorality | Build the generated native project as an IPA, use the native route | New native capabilities require a new compiled runtime or guest binary |
| Web output | Set `runtime: "web"` and an HTTPS `devURL` | Opens a web preview, not a native SwiftUI runtime |

Expo Go URLs use `exp://` or `exps://`. Generated development-client URLs use `exp+project://expo-development-client/?url=ENCODED_SERVER_URL`; their embedded HTTP server also needs local-development opt-in. The URL is passed to the installed guest's URL handler, not opened in a web view. You must supply a runtime that knows that scheme. IPAs import through upstream's existing patch/sign/container pipeline; Miniport does not reimplement that machinery.

Crepus previews refresh every two seconds while visible and try to save the last valid IR per endpoint for fallback when loading fails. Cache-write failures do not discard a successful live preview. The UI labels cached content. iOS can evict this cache; this is not a guaranteed offline package store. Preview buttons without a compiled action handler are disabled. Images and slot rotation retain the reference shell's placeholder behavior. Compile full current Crepus apps into native IPAs instead of treating this limited preview as the complete Crepus runtime.

### Can the workspace UI use Crepuscularity?

Yes: a Crepus-powered workspace presentation is possible within the supported reference View IR v3 node set (`text`, `stack`, `button`, `image`, `scroll`, `slotRotate`). This is a possible direction, not a completed workspace rewrite. The native loader, signing, Bonjour discovery, and WidgetKit host remain native. The current IR preview does not supply arbitrary native callbacks or execute Rust callbacks; wiring workspace actions would require an explicit, compiled native action bridge and tests. Current compiler IR v7 is not interchangeable with this reference IR. For a full current Crepus app, compile its generated native project and package an IPA instead.

## Copyable prompt for AI app builders

Replace the bracketed fields and give this prompt to an agent working in your app's checkout with access to the Miniport checkout. It asks for local integration artifacts, not permission to publish, sign with someone else's credentials, or change repository visibility.

```text
Package my app for Miniport.
App checkout: [path]
Miniport checkout: [path]
App name and stable ID: [name / id]
Intended runtime: [native IPA / Expo / Crepus reference preview / web]
Manifest hosting: [HTTPS object storage or database endpoint / GitHub owner/repo]
Required app interactions and widget snapshot: [requirements]

Read Miniport's README.md, LiveContainerSwiftUI/Miniport/MPResolver.swift,
Examples/tally.json, Examples/pack.json, Examples/expo-notes.json,
Examples/registry/PACK24.json, and the matching Examples/*/ir.json fixtures.
Use the checked-in schema and runtime validation, not an invented manifest format.
Read GuestExamples/project.yml and Tools/build-guests.sh for native packaging;
Tools/serve-miniport.py is the local manifest/IR fixture server, not a compiler.

Create a schema-version-1 manifest with id, name, and runtime. Use artifact for
an IPA URL, devURL for preview/development endpoints, and bundleIdentifier for
the native guest or Expo runtime where required. Keep manifest version 1
separate from Crepus IR version 3. Include only supported optional widget fields.
Resolve relative artifact/devURL paths against the fetched manifest URL and
check the resulting URLs, especially when the manifest lives under /registry/.

For storage/database distribution, prepare JSON for an HTTPS endpoint; a code
such as PACK24 with registry https://storage.example/apps resolves to
https://storage.example/apps/PACK24.json. For GitHub, put miniport.json at the
repository root: github:owner/repo uses HEAD and github:owner/repo@COMMIT pins
the ref at raw.githubusercontent.com/owner/repo/COMMIT/miniport.json.
A repository URL is not an on-phone build service. Private repositories need
an accessible manifest endpoint; do not embed tokens, keys, or credentials.

For Swift/SwiftUI/UIKit or compiled Crepus, build an arm64 iphoneos .app on
the Mac and package Payload/AppName.app in an IPA, following GuestExamples
and Tools/build-guests.sh. Use runtime "ipa" and the real bundle identifier.
Unsigned device inputs require the host's supported signing/JITLess setup;
simulator artifacts are not device IPAs. Do not bypass signing or claim that
import success proves launch, entitlements, or hardware compatibility.

For Expo, use runtime "expo", bundleIdentifier, and an exp://, exps://, or
compatible development-client devURL. Supply/import a matching Expo Go or
custom development-build IPA and a reachable development server. Miniport
does not include React Native, arbitrary native modules, or an Expo runtime.
Examples/expo-notes.json is only a connection template.

For native Crepus preview, use runtime "crepus" and a devURL serving reference
View IR v3. Read THIRD_PARTY_CREPUS.md and the renderer under
LiveContainerSwiftUI/Miniport/Crepus/. Supported nodes are text, stack, button,
image, scroll, and slotRotate. Current compiler IR v7 and Rust callbacks are
unsupported. Unwired buttons are disabled, images are placeholders, and
slotRotate shows its first phrase. Use a compiled IPA for full native behavior;
use runtime "web" plus an HTTPS devURL for web output, not native rendering.

Widgets belong to Miniport's compiled WidgetKit extension. Supply a snapshot
through manifest widget fields, then save and explicitly enable per-project
sharing. Guest extensions cannot be dynamically installed, guest state is not
automatically synchronized, and iOS controls widget refresh timing. Native
guests share the host's sandbox and system permissions: per-app containers and
widget grants are not OS security isolation or independently revocable native
permissions. Only package trusted code; do not promise App Store acceptance.

Verify the manifest and endpoint responses locally using the README's example
server and build/test commands. Use local HTTP only with explicit development
opt-in; on a phone replace 127.0.0.1 with a reachable Mac LAN address or HTTPS
endpoint. Run swift test and the relevant simulator integration tests when
their documented prerequisites are available. Test resolve/review/save,
refresh, the chosen runtime path, and widget grant/revocation where applicable.
For native/Expo execution, separately exercise a signed physical iPhone with
the required guest signer/runtime; report a missing prerequisite as unverified.

Return the manifest and packaging changes, exact local commands, hosted-path
mapping, tests actually run and their results, and remaining hardware/signing
steps. Preserve upstream licenses and notices. Do not publish artifacts, change
repository visibility, upload signing material, or deploy without my approval.
```

## Exercise the included examples

Pocket Tally and Pack Light each include a distinct native SwiftUI app in `GuestExamples/`, a reference IR preview in `Examples/`, and a widget snapshot in their manifests. The preview data is illustrative; it is not live-synced from the native guest's counter or checklist. `Examples/expo-notes.json` is a connection template, not a bundled working Expo app.

```sh
# Builds two unsigned device IPA inputs; XcodeGen must be installed.
bash Tools/build-guests.sh iphoneos
# Separate simulator inputs for import testing, not installable iPhone IPAs.
bash Tools/build-guests.sh iphonesimulator
# Keep these running in separate terminals for the UI integration tests.
python3 Tools/serve-miniport.py --no-bonjour
python3 -m http.server 8788 --bind 127.0.0.1 --directory .amp/in/guest-ipas/iphonesimulator
```

In Miniport, enable local HTTP, set Code registry to `http://127.0.0.1:8787`, and enter `tally` or `pack`. Review and save each, open its native IR preview, and independently enable widget sharing. The Widgets gallery lets you choose the allowed project and style. For a phone on your LAN, start the fixture server with `--host 0.0.0.0` and use your Mac's reachable LAN address instead of loopback.

```sh
xcodebuild -project LiveContainer.xcodeproj -scheme Miniport \
  -destination 'platform=iOS Simulator,name=Miniport verification' \
  -derivedDataPath .amp/in/SimulatorBuild \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM=AAAAA11111 test
```

The UI tests require the two servers above and an iPhone simulator named `Miniport verification` (or change the destination). Ad-hoc simulator signing includes the simulated App Group entitlements needed to exercise widget data. They cover code lookup for both examples, native IR loading, saved-library persistence, independent widget grants, style/app selection, revocation, both native IPA imports, and the simulator's explicit execution boundary. Actual SpringBoard widget placement and signed-device guest execution remain separate hardware checks.

Local verification passed 47 core tests and three UI integration tests, including edited-input/source binding and repeated project links. Additional simulator trials discovered the Mac's real Bonjour service and resolved its manifest, and loaded the saved Pocket Tally IR after its endpoint became unavailable. These verify the development preview path, not native guest execution or OS-level permission isolation.

Native import succeeded in local simulator validation. Native launch hit LiveContainer's protected simulator dyld patch; an exploratory bypass then reached an invalid-code-signature termination, not a working guest. The bypass was discarded. Simulator Run now reports that a signed iPhone host is required instead of entering this known crash path. Both device guest builds and the unsigned iPhone host build compile, but neither example has yet run inside Miniport on a signed physical iPhone. Expo execution also remains unverified until a compatible runtime IPA and development server are supplied.

A signed development host was installed and launched on an iPhone running iOS 27.3. Pocket Tally's IPA imported successfully. Selecting **Run** restarted the host, but bootstrap stopped with "JITLess mode is required since iOS 26. Please set it up in settings" and certificate-import instructions. The certificate check in [`LiveContainer/LCBootstrap.m`](LiveContainer/LCBootstrap.m#L337) confirms this requirement. On-device guest signing was not configured; host installation alone does not establish guest execution.

Run now checks for missing guest-signing credentials before creating a container or restarting the host, while preserving the built-in SideStore exception. This preflight check builds and is installed on the phone, but its device interaction test remains unverified. The simulator suite still passes three integration tests, with the two hardware-only checks skipped.

To exercise the missing-certificate regression, use a dedicated, idle iPhone without an imported guest certificate. Serve `GuestExamples`' device IPAs on the Mac, set `TEST_RUNNER_MINIPORT_DEVICE_IPA_SERVER` to that reachable server URL and `TEST_RUNNER_MINIPORT_EXPECT_MISSING_CERTIFICATE=1`, and select `-only-testing:MiniportUITests/MiniportUITests/testDeviceMissingGuestCertificate` in the signed-device `xcodebuild test` command. After trusted certificate setup, run `testSignedDeviceNativeGuests` instead; that test requires both native apps to launch and respond to interactions, not just import successfully.

No developer private key was exported to the phone during this verification. Neither native example has executed successfully inside the signed device host. No compatible Expo runtime was supplied, so Expo execution remains unverified. The 47 core tests and three simulator UI tests above do not establish device guest execution. The upstream LiveProcess increased-memory-limit entitlement was removed because Apple's provisioning rejected it for that extension. The main host retains its existing memory entitlement.

## Local and remote development

1. Start a server that returns the manifest and its native IR or compiled IPA.
2. Enable **Allow local HTTP development** on your phone. The Mac and phone must be reachable over the same network.
3. Paste its LAN manifest URL, or tap **Find on local network**. Miniport browses `_miniport._tcp`, `_crepus._tcp`, and `_expo._tcp`; it does not scan network ports. Bonjour records should include TXT `path=/miniport.json` (or another manifest path).
4. For remote work, expose the development endpoint through your own authenticated/restricted HTTPS tunnel and paste its manifest URL. Miniport does not create or pay for a tunnel or relay.

An ordinary Metro process is not guaranteed to advertise Bonjour. Advertise its **Miniport manifest**, not just the Metro port. On macOS, for example:

```sh
dns-sd -R 'My Crepus project' _miniport._tcp local 8787 path=/tally.json
```

The app requests Local Network access when discovery starts. You can stop using local HTTP and use HTTPS instead. `127.0.0.1` means the iPhone itself on hardware; it reaches the Mac from the iOS Simulator only. This runner's development server is on port **8787**; a remote user needs a reachable Mac LAN address or tunnel, not a localhost link.

## Widgets belong to the host

Four iPhone-supported families are compiled into Miniport: **small**, **medium**, **large**, and **Lock Screen rectangular**. Each widget has its own app and style selection through WidgetKit App Intents. Styles are **Paper**, **Midnight**, and **App color**. The Miniport workspace includes a gallery that renders the same widget face code.

Enable **Share project data with widgets** for each saved project that supplies `widget` fields. Refresh and save its manifest to publish changed values. Turn the switch off or remove the project to remove its shared snapshot and request a timeline reload. iOS controls refresh scheduling, so an already-rendered widget may remain visible temporarily. No promise of instantaneous deletion from SpringBoard's rendered snapshot is made.

The host removes revoked exports before committing the reduced authorization and reconciles widget data when the library opens. Storage failures surface an error; the library and shared snapshot are separate files, not an atomic transaction. Widget data uses complete file protection, so a refresh while the phone is locked can show a placeholder. iOS may retain or redact an earlier rendered snapshot. The timeline retains only the selected app ID, allowing later renders to recheck permission and data availability after unlock.

Guests cannot dynamically install their own WidgetKit extensions through LiveContainer. Apps supply data to Miniport's existing extension instead. The App Group must be signed into both the host and extension. A native guest in the same process can bypass cooperative host rules; widget sharing is not an adversarial sandbox for imported native code.

## Distribution and security limits

- LiveContainer's native loader cannot truthfully be described as an App Store-supported arbitrary IPA runtime. A separate TestFlight product would need to omit that loader and use reviewed host-compiled capabilities and bounded content/web runtimes. Apple review is not guaranteed.
- Native guest system permissions, keychain access, file access, and network access are not independently revocable iOS permissions in this shared sandbox. Use only your own trusted apps. Upstream supports multiple data containers and semi-separated keychains, not full OS isolation.
- Miniport does not compile a repository, decrypt an App Store IPA, grant missing entitlements, register guest push notifications, or install guest extensions.
- Development manifests and endpoints are trusted input after review. This fork does not pretend that a user-supplied manifest is an independently signed catalog.
- Do not publish signing certificates, private keys, tokens, or provisioning secrets. The app contains no analytics additions.

## Source, acknowledgements, and licenses

LiveContainer is vendored from [`5c4900e1f20d802c043646f55c93c66dcd131db0`](https://github.com/LiveContainer/LiveContainer/commit/5c4900e1f20d802c043646f55c93c66dcd131db0). Its **AGPL-3.0** license and notices remain in `LICENSE` and [UPSTREAM.md](UPSTREAM.md). This is a derivative, not a clean-room implementation under a permissive license. Litehook is vendored from `a7e9f599d7f0b3d77008ad62bf10cb10dab6eca9`; preserve its included license. Crepus renderer provenance and license are in `THIRD_PARTY_CREPUS.md`.

Additional inherited third-party notices include:

- **ElleKit / Évelyne Bélanger:** the bundled `CydiaSubstrate.framework` carries an ElleKit BSD-3-Clause notice in [its LICENSE](Resources/Frameworks/CydiaSubstrate.framework/LICENSE). Preserve that notice for source and binary redistribution; the framework directory name is not its license attribution.
- **Apple:** vendored headers retain Apple Public Source License 2.0 notices in [dyld_cache_format.h](litehook/external/include/dyld_cache_format.h), [fixup-chains.h](litehook/external/include/fixup-chains.h), [libproc.h](LiveContainer/Tweaks/libproc.h), and the Security code-signing headers [SecCodeSigner.h](LiveContainerSwiftUI/codesign/SecCodeSigner.h), [CSCommon.h](LiveContainerSwiftUI/codesign/CSCommon.h), and [SecStaticCode.h](LiveContainerSwiftUI/codesign/SecStaticCode.h). The [full APSL 2.0 text](ThirdPartyLicenses/Apple-APSL-2.0.txt) is included from the SPDX license list.
- **libarchive:** the vendored [archive.h](LiveContainerSwiftUI/Utilities/archive.h) and [archive_entry.h](LiveContainerSwiftUI/Utilities/archive_entry.h) retain BSD-2-Clause notices crediting Tim Kientzle and, for archive entries, Martin Matuska.
- **Apple SwiftASN1:** the Xcode project links [swift-asn1](https://github.com/apple/swift-asn1) 1.6.0 at revision `9f542610331815e29cc3821d3b6f488db8715517`, used by the PKCS#12 parsing code under `LiveContainerSwiftUI/codesign/`. Its [Apache 2.0 license](ThirdPartyLicenses/SwiftASN1-Apache-2.0.txt) and [NOTICE](ThirdPartyLicenses/SwiftASN1-NOTICE.txt) are copied from that resolved package. It is a fetched dependency, not vendored source in `Dependencies/`.
- **Linus Henze's CFastFind / PatchfinderUtils:** [LiveContainer/utils.m](LiveContainer/utils.m) retains the source attribution and copyright. The [full MIT notice](ThirdPartyLicenses/PatchfinderUtils-MIT.txt), including Pinauten GmbH's copyright, is included from the [upstream license](https://github.com/pinauten/PatchfinderUtils/blob/master/LICENSE).
- **Other LiveContainer contributors and sources:** [the upstream documentation and credits](UPSTREAM.md#credits) retain attribution for FrontBoardAppLauncher-based multitasking, SideStore P12 parsing, AltStore/SideStore integration and source updating, the original Security.framework signer, dyld memory-loading research, and UI/icon contributions. Those credits remain relevant to this derivative; this list is not a complete license audit of every inherited source or binary.

The upstream automated release and AltStore source-publication workflows are deliberately not enabled in this checkout. Building does not publish a release, register Apple resources, or upload to TestFlight.
