# Lucas

Minimal expense tracker for iPhone (es-CO, pesos): write or dictate a movement, see the month at a
glance and the balance of each bank account or card. There is no sign-up. It sends nothing to a server unless the user connects it
to their Bitácora account, which then shares the Personal list (ADR-0012); iCloud backups, if on, include its data.

The project started as "Pulso": the targets, bundle ID and `pulso://` links keep that name.

- **App:** SwiftUI + SwiftData, iOS 17+, in [`ios/`](ios/). Logic lives in `ios/Packages/PulsoCore`, tested on Linux.
- **Design:** [`docs/design/SPEC.md`](docs/design/SPEC.md)
- **Install from Linux:** [`docs/INSTALL-IOS.md`](docs/INSTALL-IOS.md)
- **Plan and decisions:** [`docs/PLAN.md`](docs/PLAN.md), [`docs/ASSUMPTIONS.md`](docs/ASSUMPTIONS.md), [`docs/adr/`](docs/adr/)

Automatic capture from bank emails and notifications is paused (ADR-0011); its code is in the `phase-2-capture` branch
and its fixtures in `parser-spec/`.

```sh
swift test --package-path ios/Packages/PulsoCore
# also against a local Bitácora server, with a throwaway account:
BITACORA_TEST_API=http://localhost:8080/v1 swift test --package-path ios/Packages/PulsoCore
```

The font is [Nunito](https://github.com/googlefonts/nunito), under the SIL Open Font License.
