# Changelog

## [Unreleased]

## [0.5.0] - 2026-12-25

### Removed

- Remove the banner `MoreAppsView`, `MoreAppsSwiftUIView` and their
  initializers on tvOS, and remove `MoreAppsFocusedBackgroundView` and
  `MoreAppsView.focusedBackgroundView` on every platform, including its
  `onImageLoadingFailure` callback. A banner left the
  area behind it to the host, so Apple TV could show no artwork for the focused
  app. Use `MoreAppsScreenView` or `MoreAppsScreen`, which draw it themselves.
  The iOS and macOS banners are unchanged.

### Fixed

- Extend the artwork of SwiftUI's `MoreAppsScreen` to the screen edges on
  Apple TV instead of leaving a black band around the safe area.
- Request failed focus artwork again on Apple TV when the app becomes active
  or the screen returns to a window, so a single-card screen does not keep
  its fallback gradient after a transient failure. A screen that is not in a
  window waits until it returns.
- Show category titles in the host app's language. They followed the languages
  of the package's own strings, so an app in Japanese showed English titles
  even when the catalog had Japanese ones. Tags are also matched the way the
  system picks an app's localization, so `en` finds a title given as `en-US`.

### Added

- Accept translations keyed by language tag for an app's `name` and `subtitle`
  in JSON catalogs, and show the one for the host app's language. Plain strings
  still work. Older releases reject a catalog with translations, so serve it at
  a new URL until all clients are updated.

## [0.4.0] - 2026-12-24

### Fixed

- Record the impression of a card inside a repeating animation even when the
  main thread stalls through the cycle in which the card becomes visible.

### Changed

- `MoreAppsPlatform` gains `.macOS`. A `switch` over it without a default
  branch needs `case .macOS:` even when building only for iOS or tvOS.

### Added

- Add SwiftUI and UIKit full-screen catalogs with localized category rows,
  initial app targeting, tvOS focus artwork, and offline fallback for public
  HTTPS catalogs. Cards size to their content, small screens expose the next
  card, and loading, saved, empty and failed catalogs are told apart. The
  existing banner and array format remain supported. Older releases read
  only the array format, so serve a version 1 catalog at a new URL.
  The screen URL initializers keep the last successful response in the app's
  Caches directory, so do not use them for private catalogs.
- Support macOS 26 with a SwiftUI banner and category rows, pointer hover,
  keyboard focus, and `NSWorkspace` deep links that fall back to the App Store.
  Older releases cannot decode a catalog that contains `macOS` entries, so
  serve the expanded catalog at a new URL until all clients are updated.

## [0.3.0] - 2026-12-19

### Added

- Call `MoreAppsView.refreshImpressions()` after adding Core Animation effects
  directly to refresh visible-card tracking.
- Add tvOS regression tests for focused card resizing, light and dark
  appearances, and changes to Reduce Motion while a card is focused.

### Changed

- Stop observing host visibility after all displayed apps have recorded an
  impression. Avoid reapplying tvOS focus styling during layout.
- Scroll vertically within constrained heights and limit impressions to visible
  cards in active scenes, including overlapping fades and paused layer seeks.
- tvOS defaults: card width 420 → 600 pt, spacing 12 → 32 pt, and Reduce
  Motion focus scale 1.02 → 1.0.
- iOS defaults: icon size 64 → 56 pt and standard compact/regular card
  widths 220/260 → up to 340/380 pt (480 pt at accessibility sizes).
- Widen app cards, stack content at iOS accessibility sizes, and show
  destination-aware captions and app initials for missing icons.
- Improve tvOS title contrast over artwork and distinguish focus with a
  border, shadow, and spacing-aware scaling that respects Reduce Motion.

## [0.2.5] - 2026-10-02

### Added

- Register Andromeda 17K's first tvOS App Store screenshot as default focus artwork.
- Resolve explicit destination artwork before the bundled default catalog through
  `MoreApp.resolvedBackgroundImageURL(for:)`.
- Validate catalog platform keys and surface bundled resource failures in debug builds.

## [0.2.4] - 2026-09-11

### Added

- Add Answer by Chance:Ask & Reflect to the remote JSON sample catalog with
  verified app metadata, artwork, and an iOS-only App Store destination.
- Omit the unverified deep link so selection uses the existing App Store policy.

### Fixed

- Use the current platform in the visible-card image-loader replacement test so
  the fixture remains eligible on both iOS and tvOS.

## [0.2.3] - 2026-09-05

### Changed

- Keep App Store identifier validation in a dedicated component parser with named ASCII digit boundaries while preserving conservative rejection of ambiguous paths.
- Route cancellation errors through the same cancellation-aware catalog failure path, removing duplicate reducer handling without changing user-visible behavior.

## [0.2.2] - 2026-09-05

### Added

- Add `MoreAppsKitCore` and `MoreAppsKitNetworking` products so Alamofire-backed
  catalog and artwork loading can be adopted independently from the core UI.
- Add the `MoreAppsImageLoading` protocol for core-only hosts and keep the
  existing `MoreAppsKit` product as a source-compatible umbrella.

### Changed

- Move the Alamofire remote JSON provider and image loader into the networking
  target while preserving the original `MoreAppsKit` default initializers.
- Document the product split and explicit image-loader injection path.

## [0.2.1] - 2026-09-02

### Added

- Let tvOS selections immediately open an installed promoted app, with automatic fallback
  to the system App Store when the app cannot be opened.
- Add optional platform-specific focus artwork and a host-owned full-screen background
  view with stale-request cancellation, dimming, crossfade, and Reduce Motion support.

### Changed

- Bypass platform presentation on tvOS so selecting a card never shows an intermediate
  popup or package-owned preview.
- Keep card VoiceOver guidance aligned with the immediate deep-link-first, App Store
  fallback behavior.
- Use Andromeda 17K's first tvOS App Store screenshot in the sample catalog and decode
  full-screen artwork independently from card-sized icons.
- Keep the current tvOS background visible until its replacement succeeds, and avoid
  caching decoded artwork whose actual bitmap cost exceeds the memory-cache budget.
- Derive focused artwork from the reducer's injected platform and retry the same URL
  when a successful catalog update starts a new data session.
- Clear host-owned focus artwork when `MoreAppsView` is released, while ownership
  tokens prevent a stale view cleanup from clearing artwork after host reuse.
- Retry identical focus artwork when ownership moves to a new `MoreAppsView`, and
  serialize URL handoffs across catalog replacements so rapid selections cannot launch
  competing destinations or continue a stale App Store fallback.
- Provide an optional artwork failure callback for host diagnostics, normalize
  non-finite dimming input, and replace scheduler polling with bounded async test
  signals.

## [0.2.0] - 2026-08-23

### Added

- Add an opt-in platform presentation policy while preserving direct URL opening as the
  source-compatible default.
- Present a StoreKit App Store overlay after iOS deep-link fallback and a focus-aware app
  detail sheet with explicit App Store and close actions on tvOS.
- Inject platform presentation through a public `MoreAppsPresenting` boundary and a TCA
  dependency, including SwiftUI presenter replacement support.

### Changed

- Validate a single numeric App Store path identifier before configuring the iOS overlay,
  while retaining the validated App Store URL as a safe fallback.
- Keep presentation effects alive through dismissal so catalog or filtering changes cancel
  stale UI, and clarify that App Store events report URL handoff rather than product-page
  loading.
- Keep tvOS presentation failures inside the host app, and retain iOS overlay state until
  StoreKit reports that its dismissal transition has finished.
- Localize platform-presentation accessibility actions and make the tvOS image cancellation
  test yield execution without busy-waiting on the main actor.

## [0.1.1] - 2026-08-23

### Added

- Add a checked-in Swift formatting policy and document its strict validation command.

### Changed

- Standardize package sources, samples, and Swift Testing files on two-space indentation
  with consistent file headers.
- Keep the README, remote JSON, and tvOS integration sample aligned with the production
  metadata, App Store destination, icon, and deep link for Andromeda 17K.
- Preserve the failing coding path and decoding context in remote-catalog diagnostics.
- Avoid retaining `MoreAppsView` across event-delivery suspension points.

## [0.1.0] - 2026-08-01

- Use the public `MoreAppsKit` Swift package to add cross-promotion UI to iOS 26.0 and tvOS 26.0 apps.
- Keep catalog state, filtering, event delivery, and deep-link fallback consistent through TCA-driven effects.
- Choose an in-memory static catalog or load remote JSON through Alamofire.
- Share each icon URL's download, decoding, and cache publication through a coalesced
  Alamofire pipeline, avoiding duplicate network and CPU work while cancelling transport
  only after its last caller or owning cell is released.
- Bound remote catalog and decoded icon memory, enforce HTTPS redirects, and require
  normalized, host-approved custom deep-link schemes.
- Ignore stale URL-opening results after a catalog session is replaced.
- Compare presentation configurations through synthesized `Equatable` conformance.
- Embed MoreAppsKit from UIKit or SwiftUI with Dynamic Type, VoiceOver, and tvOS focus support.
- Start from iOS/tvOS integration samples backed by Swift Testing coverage.
