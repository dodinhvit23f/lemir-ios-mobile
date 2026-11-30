# Lemir

Native iOS app for the Lemir De Fleur flower shop (SwiftUI, iOS 17+, iPhone,
Vietnamese). It ports the features and design of the `florist-fe` web client.

> **Status:** the logic package builds and its tests pass on Linux. The SwiftUI
> app has **never been compiled by Xcode** or run on a device. Expect compile
> fixes on the first Mac build.

## Features

| Role | Screens |
|---|---|
| Sale | Orders (create, edit, clone, status, Zalo notify, A5 bill via AirPrint), attendance, customers, products, personal dashboard |
| Florist | Orders (take, drop, finish, support), attendance, personal dashboard |
| Admin | Dashboard, orders (plus Excel export), attendance management, customers, products, categories, staff, change journal |

Orders update live while the app is open. There are no push notifications: the
backend only supports browser push.

## First build on a Mac

1. Install an Xcode whose Swift version matches `.swift-version` as closely as
   possible (the package needs Swift 6.0 or later).
2. `brew install xcodegen`
3. `cp Config/Local.xcconfig.example Config/Local.xcconfig`, then set your
   `DEVELOPMENT_TEAM` (and the auth server, see below).
4. `xcodegen && open Lemir.xcodeproj`
5. Run the package tests: `swift test --package-path Packages/LemirKit`
6. After the first clean build, consider switching `SWIFT_VERSION` in
   `project.yml` to `6.0`.

Then check on a real device: sign-in and authenticator enrolment, GPS and QR
check-in, taking photos (HEIC), printing, and live order updates between two
phones.

## Configuration

| Setting | Debug | Release |
|---|---|---|
| `API_BASE_URL` | `https://api.petal-verse.com` | same |
| `AUTH_BASE_URL` | `http://localhost:8080` | **empty: you must set it** |

`localhost` only reaches your Mac from the Simulator. On a device use the Mac's
LAN address. In `.xcconfig` files write URLs as `https:/$()/host`.

A build with a missing address starts to an error screen naming the setting.

## Layout

```
Packages/LemirKit/Sources/
  LemirCore/      business rules and protocols; no networking, no UI
  LemirData/      HTTP, token refresh, DTOs, repositories, live event stream
  LemirFeatures/  screen models (@Observable); no UI
Lemir/            SwiftUI views and Apple-only adapters
docs/api.md       the backend contract the app relies on
```

`LemirData → LemirCore ← LemirFeatures`. The app target is the only place that
wires concrete types together (`Lemir/App/AppContainer.swift`).

## Working on Linux

```sh
scripts/setup-swift-linux.sh   # once; installs under ~/.local, no sudo
scripts/check.sh               # build, test, app syntax check, import rules
```

`check.sh` only checks the **syntax** of `Lemir/`; it cannot type-check SwiftUI.

Other scripts: `generate-price-vectors.js` (price test fixtures produced by the
web client's own formulas) and `render-app-icon.js`.

## Deliberate differences from the web client

- A tab bar replaces the side drawer; lists scroll infinitely.
- Customer suggestions apply only when tapped; a phone lookup never overwrites a
  typed name.
- Florist buttons the server would reject are hidden, and florist cards show no
  deposit (the florist API does not return it).
- Weeks start on Monday.
- Failed image uploads stay in the form for retry; a save cannot be sent twice.
- If the connection drops during check-in, the app reads the history instead of
  inviting a retry that could record a check-out.
- 12-month and 3-year finance figures are summed from smaller requests, because
  the server rejects ranges of a year or more.
- Dashboard staff rows open that person's orders.
- Product codes are shown, not typed (the server assigns them).
- Category deletion and the attendance status filter are omitted: neither works
  on the web.
- Excel exports: orders download to the share sheet; the attendance export opens
  the spreadsheet link the server returns.

Not ported: help, blog and legal pages, the desktop data grid, PWA features,
order grouping and the unused "quick order" parser.

## Open items

1. **Production auth URL** is unknown. A device cannot sign in without it.
2. **Tenant check.** The auth server allows Lemir check-in and overtime only for
   tenant `public` (`LemirAttendanceRules.TENANT`), while the business API treats
   `lemir_de_fleur` as Lemir. Verify with a real account; a mismatch shows
   `ERROR_ATTENDANCE_022`.
3. **Backend bug:** the server only looks at today's attendance record, so an
   overnight check-out after midnight becomes a new check-in. The app warns.
4. An Apple Developer account is needed for device builds and release. App
   Review will need a demo account that can pass the one-time code.
5. Confirm the licence of the flower logo (it comes from SVG Repo) before
   publishing. Inter is bundled under the SIL Open Font License.
6. `Localizable.xcstrings` starts empty; Xcode fills it from the Vietnamese
   source strings when building.
