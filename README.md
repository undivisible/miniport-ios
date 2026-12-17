# Miniport

Miniport is a small iPhone host for your own apps, with an Expo-Go-like open-and-run workflow. One installed app runs a curated set of host-compiled native modules, self-contained web apps, and limited Crepus previews. It deliberately does less than LiveContainer.

The shipping project is `Miniport.xcodeproj`, generated from the root `project.yml`. It targets iOS 17+ and contains `Miniport` and `MiniportWidgets`. The host lives under `Miniport/`, with the shared content core under `Miniport/Content/`. It has no dependency on the upstream native loader or its entitlements. `LiveContainer.xcodeproj` and the inherited loader sources remain for source history and reference, not as the shipping product.

This is an App Store-oriented design, not a claim of App Store readiness or acceptance. Miniport does not import arbitrary IPAs, download executable native binaries, embed Expo Go, or compile repositories on your phone.

## Build and validate

Install Xcode, an iOS simulator runtime, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Generate the project before opening it:

```sh
xcodegen generate
open Miniport.xcodeproj
```

Select the `Miniport` scheme. To build without device signing and run the core tests:

```sh
xcodebuild -project Miniport.xcodeproj -scheme Miniport \
	-configuration Debug -sdk iphonesimulator \
	-destination 'generic/platform=iOS Simulator' \
	CODE_SIGNING_ALLOWED=NO build
swift test
```

For UI tests, first start the loopback fixture server in another terminal. The test uses port 8787 and sets the Debug registry to `/Store`:

```sh
python3 Tools/serve-miniport.py --no-bonjour
```

Choose an installed simulator and run the `MiniportUITests` target, whose sources live in `MiniportTests/`:

```sh
xcodebuild -project Miniport.xcodeproj -scheme Miniport \
	-destination 'platform=iOS Simulator,name=YOUR_SIMULATOR' \
	-only-testing:MiniportUITests test
```

Use your own Xcode signing configuration for a device. The host and widget extension need matching App Group configuration for shared snapshots. No guest certificate, JIT setup, or upstream loader configuration is part of this product.

Recorded simulator validation covers code lookup, both example apps inside the host, separate state across switching/relaunch, independent widget grants and revocation, dynamic snapshot data, and all four gallery families and three styles. A separate server-down check reopened both saved apps, and filesystem fault injection exercised the web error/retry state and clearing widget exports after a corrupt library. Core trust/resolver tests and an unsigned iPhone Release build also pass. This does not establish physical-device behavior, SpringBoard widget placement, or Apple review compliance.

## Resolve a code, URL, or GitHub source

The bundled demo catalog resolves `tally` and `pack` without a registry. An optional registry maps a code such as `PACK24` to `https://storage.example/apps/PACK24.json`.

An object store can serve the JSON, or a database-backed HTTPS endpoint can return it. No cloud provider or database credential is built into the format. Keep tokens and credentials out of manifests and URLs.

Supported source forms include a manifest URL and `github:owner/repo@ref`. The GitHub shorthand resolves the repository's root `miniport.json` at that ref. Without a ref, `github:owner/repo` uses `HEAD`. Pin a commit for reproducibility. A repository is a source pointer, not an on-device build service. Private repositories need an accessible manifest endpoint.

The example manifests have these intended public URLs **after publication**:

- `https://raw.githubusercontent.com/undivisible/miniport-ios/m/Examples/Store/tally.json`
- `https://raw.githubusercontent.com/undivisible/miniport-ios/m/Examples/Store/pack.json`

The README does not establish that these URLs are published or reachable. Resolving a source does not grant it release trust.

## Manifest and signed package

The version-1 `MPManifest` describes an app and points `artifact` at a signed JSON package for all three supported runtimes:

```json
{
	"version": 1,
	"id": "pocket-tally",
	"name": "Pocket Tally",
	"runtime": "native",
	"artifact": "https://storage.example/apps/tally.package.json"
}
```

`Miniport/Resources/catalog.json` pins each app's `id`, `code`, `name`, `summary`, `source`, and Ed25519 `publicKey`. Release builds accept HTTPS source locations only, including pasted URLs, but run content only for catalog IDs signed by their pinned publisher. The catalog source is the default code lookup location, not a URL allowlist. Changing a URL or obtaining a valid signature from an unrelated key does not make an app trusted.

A package envelope contains base64 `payload` and `signature` strings. The signature authenticates the payload bytes. The decoded payload contains:

- `schema`: `1`, independent of the manifest's `version`.
- `id` and `name`: the app identity.
- `release`: a positive integer release number.
- `format`: `native`, `web`, or `crepus`, matching `manifest.runtime`.
- `document`: a string containing a host module name, self-contained HTML, or reference View IR JSON, according to the format.
- Optional `networkOrigins`: HTTPS origins that the app may use after an explicit network grant.
- Optional `widget`: an `MPWidget` snapshot supported by the content core.

Use `Tools/package-content.swift` to sign a package with a private key **file** kept out of Git. The tool writes the signed JSON envelope and prints the public key for the catalog. Read its usage before supplying paths. Do not put private key bytes in the README, app bundle, manifest, or catalog.

For example, sign the native example with your own key; replace the paths and pin the printed public key in your reviewed catalog:

```sh
swift Tools/package-content.swift --generate-key /PRIVATE/PATH/miniport-signing.key
swift Tools/package-content.swift /PRIVATE/PATH/miniport-signing.key \
    Examples/Store/tally.native.json /OUTPUT/PATH/tally.package.json
```

For a web payload, put the HTML text in its JSON `document` field before signing. Publish a strictly higher `release` for updates. Miniport rejects installed-release rollback and changing content under the same release number. Changing the declared origins resets its network grant. Removing an app discards the installed release record, so reinstalling is not a permanent anti-rollback guarantee.

Signed packages are cached locally and revalidated against the catalog before use. A cache is not a way to bypass publisher or identity checks. HTTPS protects transport; the pinned signing key establishes package trust.

## Runtime boundaries

| Runtime | Package `document` | What runs |
| --- | --- | --- |
| `native` | Host-compiled module name, initially `pocket-tally` | Swift code already linked into Miniport |
| `web` | One self-contained HTML document with its JavaScript | A web app in `WKWebView`, initially Pack Light |
| `crepus` | Reference View IR v3 JSON encoded as a string | The limited native reference renderer |

For Swift, SwiftUI, or UIKit, integrate the module into the host target, register its module name, and rebuild Miniport. A signed native package selects an existing module. It never delivers a new binary. Native modules remain trusted host code, not independently sandboxed iOS apps.

An Expo web export can be packaged only when it becomes a self-contained HTML document with no required external bundle files. Miniport does not embed the Expo or React Native native runtime, Metro support, arbitrary native modules, or a native JavaScript API bridge. An Expo development-client URL is not a supported app package.

Crepus packages are previews of reference View IR v3, not current compiler IR v7. The reference renderer supports `text`, `stack`, `button`, `image`, `scroll`, and `slotRotate`. It does not execute Rust callbacks. Full Swift or compiled Crepus logic must be linked into the reviewed host, never downloaded as native code. See [Crepus provenance and limitations](THIRD_PARTY_CREPUS.md).

## Data and permissions

Web HTTPS data connections are denied by default using a host Content Security Policy. A per-app allow toggle enables the exact HTTPS origins declared in signed `networkOrigins`; wildcard hosts, credentials, paths, and policy injection are rejected. Revoking the grant recreates the web view under the denied policy. This controls web resource/fetch policy, not an OS-level network firewall, and does not grant native iOS permissions. Run only reviewed, trusted publishers.

Web apps use a separate `WKWebsiteDataStore` identifier per app for their web data. This separation does not turn host-compiled native modules into separate OS sandboxes. Native capabilities and system permission declarations belong to the host and require host integration and review.

Web apps can expose a `window.miniportWidget` snapshot. The host reads it only while the app is open and only after an explicit widget-sharing grant. This is not a general native JavaScript API or background synchronization service.

## Local and remote development

The Debug developer sheet provides a registry setting, explicit local HTTP opt-in, Bonjour discovery, and remote HTTPS manifest input. Use a server that returns a manifest and its signed package, including for Crepus preview data. A bare IR endpoint is not a replacement for the package contract.

1. Serve your manifest and signed package on a reachable Mac address.
2. For plain HTTP on your LAN, enable local HTTP in the Debug developer sheet.
3. Enter the manifest URL, resolve a registry code, or discover the service through Bonjour.
4. For remote development, use an HTTPS endpoint that serves the manifest and signed package. Miniport does not create a tunnel or relay.

On a physical iPhone, `127.0.0.1` means the phone, not your Mac. Use the Mac's LAN address or a reachable HTTPS endpoint. Discovery needs Local Network permission and a compatible service advertisement. Release builds have no registry override, Bonjour browser, or local-HTTP opt-in. Package signatures still matter during development. Discovery does not convert a stock Metro/Crepus endpoint into a compatible signed package, and the minimal host has no hot-reload engine: publish a higher release, then resolve and add it again.

## Widgets belong to Miniport

`MiniportWidgets` is a compiled WidgetKit extension with four families: small, medium, large, and Lock Screen rectangular. The three styles are Paper, Midnight, and App color. Apps supply snapshots to this extension, not downloadable widget code or guest extensions.

Enable widget sharing explicitly for each app. Package widget data provides a snapshot; web apps can provide the optional live snapshot while open. Revoking sharing or removing an app removes its shared export and requests a timeline reload. iOS controls refresh timing and can retain an already-rendered snapshot temporarily. Do not promise immediate removal from the Lock Screen or SpringBoard.

## Integrate your app

Start with `Examples/Store/tally.json` and `tally.package.json` for a native module, or `pack.json` and `pack.package.json` for web content. The source documents are `Examples/Store/tally.native.json` and `Examples/Store/pack.html`.

1. Pick a stable app ID and one supported runtime.
2. Link new native behavior into `Miniport/`, or prepare a self-contained web document or supported Crepus reference IR.
3. Sign the payload with `Tools/package-content.swift` using a private key file outside Git.
4. Prepare the version-1 manifest with the package URL, then pin the app and public key in the catalog.
5. Validate locally before publishing. Publication, catalog changes for distribution, and App Store submission are separate operator actions.

### Copyable prompt for an AI app builder

Replace the bracketed fields and give this to an agent with both checkouts available:

```text
Package my own app for Miniport.
App checkout: [path]
Miniport checkout: [path]
Stable app ID and name: [id and name]
Runtime: [native / web / crepus]
Hosting: [HTTPS storage or database endpoint / GitHub owner/repo@ref]
Required interactions, network origins, and widget snapshot: [requirements]
Private signing key file outside Git: [path, or report that it is unavailable]

Read README.md, project.yml, Miniport/Content/, the bundled catalog, the
Examples/Store manifests and packages, and Tools/package-content.swift.
Use their actual schema and tool arguments rather than inventing either.
Prepare a version-1 MPManifest with artifact pointing to a signed package.
Use payload schema 1, the stable id/name, a positive integer release, matching
format/runtime, and a string document. Sign with the provided key file and
return the public key for catalog review. Never expose the private key.

For native, link the module into Miniport and register its compiled module
name. Do not package an IPA or downloadable native executable. For web,
produce one self-contained HTML document. Expo web output is acceptable only
in that form; no Expo/React Native native runtime or native JS bridge exists.
For crepus, use reference View IR v3 only, with no Rust callbacks or IRv7.
Compile full Swift or Crepus logic into the host when native behavior is needed.

Declare only required HTTPS networkOrigins. Explain the explicit per-app
network and widget grants. Widgets use the compiled extension; optional
window.miniportWidget is read only while the web app is open and authorized.
For a registry code, prepare CODE.json. For github:owner/repo@ref, prepare
root miniport.json. Do not embed credentials or assume private repo access.

Generate Miniport.xcodeproj with xcodegen generate. Run swift test and the
available Miniport build/UI tests. Exercise resolve, signature rejection,
runtime/format mismatch, cached reopening, network denial/allowlisting,
per-app web storage, and widget grant/revocation where applicable. Report
exact commands and actual results, plus missing device or server checks.
Return integration changes, hosting paths, public-key/catalog changes for
review, and limitations. Preserve licenses. Do not publish, deploy, push,
change repository visibility, or claim App Store acceptance.
```

## Distribution responsibilities

This bounded-content design does not guarantee compliance with Apple's App Review Guidelines, including 2.5.2 and 4.7. The operator remains responsible for release catalog curation, source links, moderation, privacy disclosures, age requirements, and any other applicable obligations. Review every compiled capability and distributed package. A successful build or package signature is not an App Store approval.

Before submission, configure an owned HTTPS universal-link domain and associated-domain entitlement for the indexed apps, review current 4.7 requirements including age and consent obligations, complete privacy and moderation processes, and validate on physical devices. The current `miniport://app?id=…` widget link is a custom scheme, not a universal link. This checkout has not been uploaded to TestFlight or submitted. The present icon is inherited artwork from LiveContainer and should be reviewed with the rest of the submission branding.

## Source, acknowledgements, and licenses

This repository derives from [LiveContainer](https://github.com/LiveContainer/LiveContainer), vendored at [`5c4900e1f20d802c043646f55c93c66dcd131db0`](https://github.com/LiveContainer/LiveContainer/commit/5c4900e1f20d802c043646f55c93c66dcd131db0). Thanks to its maintainers and contributors. Its **AGPL-3.0** license and notices remain in `LICENSE` and [UPSTREAM.md](UPSTREAM.md). The new shipping target does not erase the repository's derivative history or relicense inherited code. This is not a claim of a permissively licensed clean-room repository.

Litehook is retained at `a7e9f599d7f0b3d77008ad62bf10cb10dab6eca9` under [MIT](litehook/LICENSE), credited to Lars Fröder. Reference SwiftUI renderer code comes from [Crepuscularity](https://github.com/Tschk/crepuscularity) under ISC, credited to The Software Company of Hong Kong & Contributors. Preserve [its provenance and full notice](THIRD_PARTY_CREPUS.md).

Additional inherited third-party notices include:

- **ElleKit / Évelyne Bélanger:** the retained `CydiaSubstrate.framework` carries an ElleKit BSD-3-Clause notice in [its LICENSE](Resources/Frameworks/CydiaSubstrate.framework/LICENSE). Preserve that notice for source and binary redistribution; the framework directory name is not its license attribution.
- **Apple:** vendored headers retain Apple Public Source License 2.0 notices in [dyld_cache_format.h](litehook/external/include/dyld_cache_format.h), [fixup-chains.h](litehook/external/include/fixup-chains.h), [libproc.h](LiveContainer/Tweaks/libproc.h), and the Security code-signing headers [SecCodeSigner.h](LiveContainerSwiftUI/codesign/SecCodeSigner.h), [CSCommon.h](LiveContainerSwiftUI/codesign/CSCommon.h), and [SecStaticCode.h](LiveContainerSwiftUI/codesign/SecStaticCode.h). The [full APSL 2.0 text](ThirdPartyLicenses/Apple-APSL-2.0.txt) is included from the SPDX license list.
- **libarchive:** the retained [archive.h](LiveContainerSwiftUI/Utilities/archive.h) and [archive_entry.h](LiveContainerSwiftUI/Utilities/archive_entry.h) have BSD-2-Clause notices crediting Tim Kientzle and, for archive entries, Martin Matuska.
- **Apple SwiftASN1:** the legacy project references [swift-asn1](https://github.com/apple/swift-asn1) 1.6.0 at revision `9f542610331815e29cc3821d3b6f488db8715517` for PKCS#12 parsing under `LiveContainerSwiftUI/codesign/`. Its [Apache 2.0 license](ThirdPartyLicenses/SwiftASN1-Apache-2.0.txt) and [NOTICE](ThirdPartyLicenses/SwiftASN1-NOTICE.txt) are copied from that resolved package. It is a fetched dependency, not vendored source in `Dependencies/`, and is not a dependency claim for the new host.
- **Linus Henze's CFastFind / PatchfinderUtils:** [LiveContainer/utils.m](LiveContainer/utils.m) retains the source attribution and copyright. The [full MIT notice](ThirdPartyLicenses/PatchfinderUtils-MIT.txt), including Pinauten GmbH's copyright, is included from the [upstream license](https://github.com/pinauten/PatchfinderUtils/blob/master/LICENSE).
- **Other LiveContainer contributors and sources:** [upstream documentation and credits](UPSTREAM.md#credits) retain attribution for FrontBoardAppLauncher-based multitasking, SideStore P12 parsing, AltStore/SideStore integration and source updating, the original Security.framework signer, dyld memory-loading research, and UI/icon contributions. This list is not a complete license audit of every inherited source or binary.

Building does not publish a release, register Apple resources, or upload to TestFlight. Preserve applicable licenses and notices when redistributing source or binaries.
