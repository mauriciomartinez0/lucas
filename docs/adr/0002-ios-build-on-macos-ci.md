# ADR-0002: Build the iOS app with Xcode on macOS CI, install from Linux with xtool

Status: accepted

**Context.** No Mac is available. Verified on 2026-11-28: with xtool on Linux, SwiftData's `@Model` macro does not
compile (macOS-only plugin), and App Intents compile but `Metadata.appintents` is not generated, so Shortcuts would
not discover the intents. String Catalogs also need Xcode's compiler.
**Decision.** The Xcode project is generated with XcodeGen and built on a GitHub Actions macOS runner with
`CODE_SIGNING_ALLOWED=NO`, producing an unsigned `Pulso.ipa` artifact. Locally: `gh run download` then
`xtool install Pulso.ipa`, which signs it with the Apple account and installs it on the iPhone.
All business logic lives in `PulsoCore`, a plain Swift package tested on Linux with `swift test`.
**Consequences.** iOS UI iterations take one CI run (~5–10 min). Phase 1a is a spike that proves the whole chain
(including an intent visible in Shortcuts) before building features.
**Alternatives.** Replace SwiftData with SQLite/GRDB to build with xtool — still blocked by App Intents metadata.

**Update, 2026-12-28.** The app no longer has App Intents, and macOS runners can take hours to be available.
`ios/scripts/xtool_build.py` also builds the installer on Linux: it writes the code of SwiftData's macros in a copy of
the sources, converts the String Catalog and takes the compiled asset catalogs from `ios/Prebuilt`. The app's sources
stay the same for both builds. CI is still needed for the screenshots and for the store checks, one of which proves
that the written code defines the same data as the macros (job "Open a store from the macros").
