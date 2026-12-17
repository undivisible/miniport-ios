# THIRD_PARTY_CREPUS.md

Provenance of the Crepus View IR code compiled into `LiveContainerSwiftUI/Miniport/Crepus/`.

## Upstream

- **Project:** Tschk/crepuscularity (Crepuscularity)
- **Source repository:** https://github.com/Tschk/crepuscularity
- **License:** ISC — Copyright (c) 2026 The Software Company of Hong Kong & Contributors. Full text below.
- **Reference commit (branch head at porting time):** `49377c9c2cb4066acfc59386c18f94c123dc804f` (2026-10-20, "feat(angular,solid): lower custom directives, content queries, and SolidStart middleware/router/config")

## Ported files

| Local file | Upstream file | Upstream blob (git) | Last upstream commit touching it |
|---|---|---|---|
| `CrepusViewIrModels.swift` | `examples/native-shells/ios/Sources/NativeShell/ViewIrModels.swift` | `afd26354059edd13eba0cd86993247ead970587b` | `1845278c8de148c34a5e6b41e59ad737e6386af6` (2026-10-19, "docs: record target contracts and dated audit verification"; introduced in `c9c0b88d3ce4a0075042431403128686b0771a74`) |
| `CrepusViewIrTreeView.swift` | `examples/native-shells/ios/Sources/NativeShell/ViewIrTreeView.swift` | `fb939efcffadf34f1ec7a7dc3c9f15da0ce8a712` | `1845278c8de148c34a5e6b41e59ad737e6386af6` (introduced in `c9c0b88d3ce4a0075042431403128686b0771a74`) |

## What was changed

- **Removed:** `NativeShellResources` bundle lookup and `ViewIr.loadFixture(bundle:)` (SwiftPM resource-bundle plumbing that does not apply inside the LiveContainerSwiftUI synchronized framework target). `ViewIrLoadError` remains for source compatibility.
- **Removed:** `FixtureRootView` and its `#Preview` block (bundled-fixture demo view).
- **Adapted (CrepusViewIrTreeView.swift):** Button actions forward an opaque `onClick` string through an optional `onAction` closure. Buttons are disabled when no callback is supplied. Text styling has availability-checked iOS 16 modifiers and an iOS 15 fallback. The six reference node kinds and decoding contract remain unchanged.
- **Unchanged:** `ViewIr`, `StackAxis`, `ViewStyle`, `ViewNode` (decode logic identical to blob `afd26354`).

## What is new (not upstream)

- `MPCrepusIRError`, `MPCrepusIRLoader` (1 MiB cap, HTTP status check), and `MPCrepusPreview` (phase state machine, 2 s auto-refresh loop, retry UI) in `MPCrepusPreview.swift`. These are original to this fork and are the glue between the endpoint and the ported renderer; they contain no upstream code.

## IR schema scope

The ported renderer accepts the fixture-era View IR schema (`version: 3`): node kinds `text`, `stack`, `button`, `image`, `scroll`, `slotRotate`. Upstream's authoritative compiler is at `IR_VERSION = 7` (with `input`, `picker`, `toggle`, `badge`, etc.). Newer versions are rejected rather than silently rendered incompletely. Images remain reference-shell placeholders; slot rotation shows the first phrase. No Rust callbacks execute. Compile current native Crepus projects into an IPA for the native guest path instead.

## ISC License

```
ISC License

Copyright (c) 2026 The Software Company of Hong Kong & Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```
