# MoreAppsKit

MoreAppsKit is a reusable Swift package for cross-promoting your own apps with
clean, horizontally scrolling App Store-style cards. It filters the catalog for
the host platform, removes the current app, can present platform-native store
entry points, and emits optional closure-based events without collecting user
data.

The implementation uses The Composable Architecture (TCA) for state and effects,
`swift-dependencies` for replaceable host and URL-opening dependencies, Alamofire
for remote JSON and image HTTP requests, and a
`UICollectionViewDiffableDataSource` for UIKit updates. macOS uses native SwiftUI.

## Requirements

- Xcode 26.0 or newer with the Swift 6.2 toolchain
- Swift 5 language mode (`swift-tools-version: 5.9`)
- iOS 26.0 or newer
- tvOS 26.0 or newer
- macOS 26.0 or newer

watchOS and visionOS are not supported.

## Installation

In Xcode, choose **File > Add Package Dependencies** and enter
`https://github.com/swift-man/MoreAppsView.git`. To declare it in another Swift
package:

```swift
dependencies: [
  .package(
    url: "https://github.com/swift-man/MoreAppsView.git",
    .upToNextMinor(from: "0.5.0")
  )
]
```

Before 1.0, a minor release can remove public API, so this accepts patch
releases only. In Xcode, choose the **Up to Next Minor Version** rule.

Then add `MoreAppsKit` to the consuming target and import it:

```swift
import MoreAppsKit
```

`MoreAppsKit` is the compatibility umbrella product. It includes the core UI and
the Alamofire-backed networking implementations. Existing integrations can
keep importing `MoreAppsKit`.

**Upgrading from an iOS/tvOS-only release:** `MoreAppsPlatform` now includes
`.macOS`. If a `switch` handles only `.iOS` and `.tvOS` without a default
branch, add `case .macOS:` even when building only for iOS or tvOS.

Projects that do not need remote JSON or
remote artwork can add only `MoreAppsKitCore`; projects that provide their own
UI host can add `MoreAppsKitCore` and opt into `MoreAppsKitNetworking` separately.
The core product has no Alamofire dependency. The package resolves compatible
versions of TCA, Dependencies, and Alamofire transitively for the products that
use them; the host app does not need to add those products to its own target.
The current package version is recorded in [VERSION.txt](VERSION.txt), and shipped
changes are listed in [CHANGELOG.md](CHANGELOG.md).

The split products expose the following boundaries:

- `MoreAppsKitCore`: models, TCA feature state, navigation/presentation contracts,
  UIKit/SwiftUI views, and the `MoreAppsImageLoading` protocol. It does not
  import Alamofire.
- `MoreAppsKitNetworking`: `RemoteJSONMoreAppsProvider` and the
  Alamofire-backed `MoreAppsImageLoader` implementation.
- `MoreAppsKit`: the compatibility umbrella that re-exports both products and
  retains the original default initializers.

When using the split products directly, pass the networking loader explicitly:

```swift
import MoreAppsKitCore
import MoreAppsNetworking

#if os(macOS)
let moreAppsView = MoreAppsView(apps: apps, imageLoader: MoreAppsImageLoader.shared)
#elseif os(iOS)
let moreAppsView = MoreAppsView(
  configuration: .default,
  opener: DefaultMoreAppsOpener.shared,
  imageLoader: MoreAppsImageLoader.shared
)
#else
let moreAppsView = MoreAppsScreenView(
  provider: StaticMoreAppsProvider(apps: apps),
  configuration: .default,
  imageLoader: MoreAppsImageLoader.shared,
  opener: DefaultMoreAppsOpener.shared
)
#endif
```

## Static catalog

Each app supplies a separate destination for each supported platform. The same
metadata array can therefore be shared by iOS, tvOS and macOS hosts.
The examples below use the UIKit banner on iOS. For a Mac banner, include a
`.macOS` destination and use [MoreAppsView(apps:)](#macos-integration). Apple TV
has no banner: use the [full screen](#tvos-integration), which draws the focused
app's artwork itself.

```swift
import MoreAppsKit
import UIKit

let apps = [
  MoreApp(
    id: "word-rush",
    bundleIdentifier: "com.example.wordrush",
    name: "Word Rush",
    subtitle: "Fast-paced typing challenge",
    iconURL: URL(string: "https://example.com/wordrush.png"),
    destinations: [
      MoreAppDestination(
        platform: .iOS,
        appStoreURL: URL(
          string: "https://apps.apple.com/app/id1234567890"
        )!,
        deepLinkURL: URL(string: "wordrush://home")
      )
    ],
    sortOrder: 10
  ),
  MoreApp(
    id: "andromeda-17k",
    bundleIdentifier: "me.gorani.Andromeda17K",
    name: "Andromeda 17K: Clock&Wallpaper",
    subtitle: "17K galaxy panorama and full-screen clock",
    iconURL: URL(
      string: "https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/fd/e7/8a/fde78abc-df06-a02f-0ccb-e3bc68c973c3/App_Icon-marketing.lsr/512x512bb.jpg"
    ),
    destinations: [
      MoreAppDestination(
        platform: .tvOS,
        appStoreURL: URL(
          string: "https://apps.apple.com/us/app/andromeda-17k-clock-wallpaper/id6786789129"
        )!,
        deepLinkURL: URL(string: "andromeda17k://"),
        backgroundImageURL: URL(
          string: "https://is1-ssl.mzstatic.com/image/thumb/"
            + "PurpleSource221/v4/f2/47/f8/"
            + "f247f87c-b756-f833-1307-aee7f81f65db/"
            + "Simulator_Screenshot_-_Apple_TV_4K__U00283rd_generation_U0029_-_"
            + "2026-07-29_at_15.54.24.png/1920x1080bb.png"
        )
      )
    ],
    sortOrder: 20
  )
]

let moreAppsView = MoreAppsView(
  configuration: .init(
    showsTitle: true,
    hidesWhenEmpty: true,
    allowedCustomDeepLinkSchemes: ["wordrush", "andromeda17k"]
  )
)
moreAppsView.setApps(apps)
```

`StaticMoreAppsProvider` is useful when the caller wants the same provider-based
loading flow without a network request:

```swift
let provider = StaticMoreAppsProvider(apps: apps)
await moreAppsView.load(using: provider)
```

Names and subtitles set in code are shown as they are. Pass text that is
already localized, such as `String(localized:)`. A JSON catalog can carry the
[translations](#translated-names-and-subtitles) itself.

## iOS integration

Use a vertically scrolling host so large accessibility text remains reachable
in landscape. If the screen already scrolls vertically, add the row to that
content instead of nesting another vertical scroll view. Platform presentation
takes an explicit host controller:

```swift
final class AppsViewController: UIViewController {
  private lazy var moreAppsView = MoreAppsView(
    configuration: .init(
      allowedCustomDeepLinkSchemes: ["wordrush"],
      selectionBehavior: .platformPresentation
    ),
    presentingViewController: self
  )

  override func viewDidLoad() {
    super.viewDidLoad()

    let scrollView = UIScrollView()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    moreAppsView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scrollView)
    scrollView.addSubview(moreAppsView)

    let safe = view.safeAreaLayoutGuide
    let content = scrollView.contentLayoutGuide
    NSLayoutConstraint.activate([
      scrollView.topAnchor.constraint(equalTo: safe.topAnchor),
      scrollView.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
      scrollView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      moreAppsView.topAnchor.constraint(equalTo: content.topAnchor),
      moreAppsView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
      moreAppsView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      moreAppsView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      moreAppsView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
    ])

    moreAppsView.onEvent = { event in
      // Forward to analytics only if your app chooses to do so.
      print(event)
    }
    moreAppsView.setApps(apps)
  }
}
```

At standard text sizes, iOS cards use up to 340 points in compact layouts and
380 in regular layouts. Accessibility sizes use up to 480 points. Cards fit
the available width after insets. At accessibility sizes or below 220 points
of available width, the icon moves above the text and the app name can span
four lines, with up to three lines for the subtitle. Allow the row to grow
vertically. Dynamic Type, semantic colors, VoiceOver, and touch highlighting
are enabled by default. With `.platformPresentation`, a successful deep link
opens the installed app; otherwise StoreKit displays Apple's App Store overlay
in the view controller's active window scene. If the overlay cannot load, the
validated App Store URL remains the fallback.

See [Samples/iOS/MoreAppsExampleViewController.swift](Samples/iOS/MoreAppsExampleViewController.swift)
for a complete example.

## tvOS integration

Apple TV shows the catalog as a full screen, `MoreAppsScreenView` in UIKit or
`MoreAppsScreen` in SwiftUI. The banner `MoreAppsView` is not available on
tvOS: a banner leaves the area behind it to the host, so the focused app's
artwork could be missing. The screen fills itself with that artwork and needs
no background view from the host.

Only apps with a `.tvOS` destination are displayed. Cards fit the available
width up to 600 points, with 32 points between them by default. Below 360
points of card width, the icon moves above the text. Action captions wrap at
narrow widths. Focus adds a border and shadow within the row. Scaling respects
both card spacing and the smaller horizontal inset. It stops when either inset
is zero or Reduce Motion is enabled.

```swift
final class TVAppsViewController: UIViewController {
  private lazy var moreAppsView = MoreAppsScreenView(
    provider: StaticMoreAppsProvider(apps: sharedCatalog),
    configuration: .init(
      title: "More Apps on Apple TV",
      cardSpacing: 28,
      allowedCustomDeepLinkSchemes: ["andromeda17k"]
    ),
    imageLoader: MoreAppsImageLoader.shared,
    opener: DefaultMoreAppsOpener.shared
  )

  override func viewDidLoad() {
    super.viewDidLoad()

    moreAppsView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(moreAppsView)

    NSLayoutConstraint.activate([
      moreAppsView.topAnchor.constraint(equalTo: view.topAnchor),
      moreAppsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      moreAppsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      moreAppsView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }
}
```

Pin the screen to the edges of its container, not to the safe area: the
artwork reaches the screen edges while the rows stay inside the safe area.
SwiftUI's `MoreAppsScreen` does this itself. For a remote catalog, use
`MoreAppsScreenView(url:)` as shown in the
[full-screen catalog](#full-screen-catalog-ios-tvos-and-macos) section.

When the focused destination has a `backgroundImageURL`, the screen requests
artwork with a maximum decoded dimension of 1,920 pixels, applies a dark
legibility overlay, and crossfades it behind the cards. Focus changes cancel
stale work and keep the current image visible until its replacement succeeds;
a load failure or destination without artwork clears the previous image and
leaves the screen's dark blue gradient. Failed artwork is requested again when
the app becomes active while the screen is in a window, when the screen returns
to a window, when focus moves to another card and back, and when the catalog is
loaded again.
Reduce Motion disables the crossfade. The sample catalog uses Andromeda 17K's
first App Store tvOS screenshot; for production catalogs, hosting approved
artwork on a URL you control avoids depending on a storefront asset URL
remaining stable.

When `backgroundImageURL` is omitted, focus artwork falls back to the package's
fixed first App Store screenshot catalog in `Resources/DefaultBackgrounds.json`.
The initial default is Andromeda 17K on tvOS. An explicit destination URL always
overrides this default; unknown apps or platforms without a destination have no
fallback. No App Store metadata lookup is performed. Use
`MoreApp.resolvedBackgroundImageURL(for:)` to inspect the effective URL.
Omitting an image URL opts into defaults; there is no per-app disable flag.
This catalog applies to focus artwork only; presentation requests preserve the
destination's explicitly supplied image URL.

Selecting a card immediately tries the validated deep link. If the system accepts
it, the installed app opens; otherwise MoreAppsKit hands the validated App Store
URL to the system App Store app. No intermediate popup or package-owned preview is
presented. Additional selections are ignored until that URL handoff completes, so
multiple external destinations cannot race. tvOS does not provide `SKOverlay` or an
in-app App Store product controller, so the final App Store experience always belongs
to the system.
Replacing the catalog does not unlock an already-started system URL handoff. Its
completion releases the selection lock, while an obsolete deep-link failure cannot
continue to the previous catalog's App Store fallback.

See [Samples/tvOS/MoreAppsExampleViewController.swift](Samples/tvOS/MoreAppsExampleViewController.swift)
for a complete example.

## macOS integration

See the [macOS example](Samples/macOS/MoreAppsExample.swift).
Use `MoreAppsView(apps: apps)` for a SwiftUI banner or
`MoreAppsScreen(url: catalogURL, focusedAppID: initialID)` for a complete window.
Cards support pointer hover and keyboard focus. The same TCA reducer filters by
the host bundle and platform, while NSWorkspace handles eligible deep links
and external App Store URLs. No UIKit or StoreKit overlay is required.
Sandboxed Mac hosts need outgoing network access to fetch the catalog and artwork.

Use a single version 1 catalog for all three platforms. Add this entry to the
appropriate app’s `destinations` array only if it has a Mac product (replace the sample ID):

```json
{"platform":"macOS","appStoreURL":"https://apps.apple.com/app/id2222222222"}
```

Older clients reject unknown platform values when decoding the entire document.
Serve the expanded catalog at a new URL until all clients support macOS.
The existing sample URL intentionally remains compatible with older releases.

## Full-screen catalog (iOS, tvOS and macOS)

Use the `MoreAppsKit` product for a complete screen. Present it as a navigation
destination or full-screen cover, without an enclosing scroll view:

```swift
import MoreAppsKit
import SwiftUI

struct Catalog: View {
  let catalogURL: URL

  var body: some View {
    MoreAppsScreen(url: catalogURL, focusedAppID: "andromeda-17k",
      allowedCustomDeepLinkSchemes: ["andromeda17k"])
  }
}
```

In UIKit, set the host controller's root view in `loadView()`:

```swift
view = MoreAppsScreenView(url: catalogURL, focusedAppID: "andromeda-17k",
  allowedCustomDeepLinkSchemes: ["andromeda17k"])
```

Omit both optional arguments for ordinary entry. Only allow custom schemes
trusted by the host. Selecting a card tries its eligible deep link, then the
iOS StoreKit overlay (external fallback) or the external store on tvOS and macOS.
There is no detail screen. The initial ID scrolls into view once; iOS outlines
the card, while tvOS prefers it for focus and follows focus with artwork.
On macOS, the screen scrolls to the card and requests keyboard focus.
If neither destination is allowed, the card remains disabled: it can scroll
into view, but keyboard focus is not guaranteed.
Missing or filtered IDs leave the default position unchanged. Keep the same
screen instance to preserve positions. Changing SwiftUI input values other
than the event callback creates a new screen. In particular, changing only
`focusedAppID` starts a new catalog load and reveals the new target once.
Updating only `onEvent` preserves the current load, scroll position and session.
Each screen creates its Alamofire session on first load and reuses it for
retries and refreshes. Each attempt still requests the catalog anew.
For UIKit's `MoreAppsScreenView(url:)`, each new view instance owns a separate session.

Serve [catalog.json](Samples/RemoteJSON/catalog.json) over HTTPS. The version 1
object contains `categories` and `apps`. Each category has a unique nonempty
`id`, localized `title` map (language tags, with English fallback) and integer
`sortOrder`. Each app optionally references one `categoryID` and can have a
[translated name and subtitle](#translated-names-and-subtitles). Eligible apps
are sorted within each row; rows sort by category priority then ID. Empty
categories disappear. Unknown or absent IDs collect in a final Other row.
An ungrouped array still produces one row without a category heading.
In array catalogs, apps with the same embedded category ID share one row.
If their metadata differs, the first eligible app in display order supplies
the row title and category priority.
The iOS and macOS banner views remain single rows.

The provider resolves each version 1 reference into read-only `MoreApp.category`
metadata. Encoding the returned apps as an array preserves that metadata inline
for reuse with a static provider. Apps without a category omit the field.

Screen URL initializers fetch on first attachment and atomically cache the
last successfully decoded public response per URL in the app's Caches directory.
On fetch or decoding failure they try that response, which can be stale or
evicted by the OS. Do not use these initializers for private catalogs.
The screen labels saved results and offers Refresh. Without usable data a
failed request offers Try Again, while a successful empty result replaces
old data without suggesting a network failure. Loading placeholders are
static and announced as one accessibility element. The standalone provider
below does not add this disk fallback.

On compact iPhones the screen leaves room for the next card in multi-app
rows. Single cards expand to fit up to 480 points. Each row uses the tallest
measured caption and title combination, including Dynamic Type. Category
names follow the host app's language, which can be one that the package's own
strings lack. On Apple TV, a dark blue background remains visible when a
focused app has no usable screenshot.

## Remote JSON

`RemoteJSONMoreAppsProvider` uses Alamofire, requires HTTPS throughout redirects,
limits catalog responses to one megabyte, validates HTTP status codes, and
distinguishes transport/HTTP failures from JSON decoding failures.
The manual load and reload calls below are for the UIKit banner on iOS.
On macOS, use [MoreAppsScreen(url:)](#macos-integration) for automatic loading.

```swift
let endpoint = URL(string: "https://example.com/more-apps.json")!
let provider = RemoteJSONMoreAppsProvider(url: endpoint)
let moreAppsView = MoreAppsView(
  configuration: .init(
    allowedCustomDeepLinkSchemes: [
      "reactionspeed",
      "andromeda17k",
      "sharedcompanion",
    ]
  )
)

Task {
  await moreAppsView.load(using: provider)
}
```

Call `await moreAppsView.reload()` to fetch again with the most recently supplied
provider. Starting another provider load cancels the prior TCA effect so a stale
response cannot replace newer state.

The optional `backgroundImageURL` belongs to each platform destination. The tvOS screen
reads it from the matching tvOS destination for its focus artwork, and
older catalogs that omit it continue to decode. The JSON schema is demonstrated in
[Samples/RemoteJSON/more-apps.json](Samples/RemoteJSON/more-apps.json).
Omitted artwork also uses the same registered default screenshot fallback.
An unknown platform string fails decoding instead of accidentally exposing an app
on the wrong platform.

### Translated names and subtitles

In an array or a version 1 catalog, `name` and `subtitle` can each be one
string for every language or translations keyed by language tag:

```json
{
  "id": "andromeda-17k",
  "bundleIdentifier": "me.gorani.Andromeda17K",
  "name": {"en": "Andromeda 17K", "ko": "안드로메다 은하 17K"},
  "subtitle": {
    "en": "17K galaxy panorama and full-screen clock",
    "ko": "17K 은하 파노라마와 전체 화면 시계",
    "ja": "17Kの銀河パノラマと全画面の時計"
  },
  "destinations": [
    {"platform": "tvOS", "appStoreURL": "https://apps.apple.com/app/id6786789129"}
  ],
  "sortOrder": 20
}
```

`MoreApp.name` and `subtitle` return the translation for the language the host
app is displayed in (`Bundle.main.preferredLocalizations`). Tags are matched the
way the system picks an app's localization, so an app in `zh-HK` shows a
`zh-Hant` translation but not a `zh-Hans` one. Without a match they return
English, then any other translation. Blank translations are skipped. If none is
left, the name is the app's `id` and the subtitle is `nil`. Category titles
follow the same rule. Encoding an app keeps all of its translations.

Older releases reject a catalog that contains translated names or subtitles.
Serve it at a new URL until all clients are updated.

## Filtering rules

MoreAppsKit applies these rules before a diffable snapshot:

1. Keep only apps with a destination matching the compiled host platform.
2. Remove the app whose `bundleIdentifier` matches `Bundle.main.bundleIdentifier`.
3. Keep the first app for each duplicated `id`.
4. Sort by ascending `sortOrder`, preserving input order for ties.
5. Apply `maximumNumberOfItems`, when configured.

Consequently, an iOS host never displays a tvOS-only app, and a tvOS host never
displays an iOS-only app. With `hidesWhenEmpty` enabled, `MoreAppsView` hides itself
when the filtered result is empty.

## Selection and App Store presentation

`MoreAppsConfiguration.selectionBehavior` supports two policies:

- `.directOpen` preserves the original behavior and remains the default.
- `.platformPresentation` uses an iOS StoreKit overlay. On tvOS and macOS it intentionally
  matches `.directOpen`, so no presenter or presenting view controller is needed.

In direct-open mode, the TCA reducer:

1. Validates the platform's `deepLinkURL` against the host's policy.
2. Asks the opener to handle an allowed deep link, if present. The default
   opener uses `UIApplication.shared.open` on iOS and tvOS and
   `NSWorkspace.shared.open` on macOS.
3. Stops when the completion result is `true`.
4. Opens `appStoreURL` when the deep link is absent, rejected, or reports failure.
5. Emits the matching `openedApp`, `openedAppStore`, or `failedToOpen` event.

MoreAppsKit never calls `canOpenURL`, so it does not require the host to add custom
schemes to `LSApplicationQueriesSchemes` or make any other `Info.plist` change.
The target app must configure its own URL scheme or Universal Link if it wants to
accept the supplied deep link. HTTPS deep links use the system's
`universalLinksOnly` option so a missing target app falls back to the App Store
instead of opening Safari. Plain HTTP and unlisted custom or system-action schemes
are rejected. Add only the target apps' trusted scheme names to
`allowedCustomDeepLinkSchemes`; its default is an empty set.

In platform-presentation mode, iOS tries the same validated deep link first. A
failed or missing deep link presents `SKOverlay` using the numeric identifier in
the validated App Store URL, and a presentation failure safely falls back to the
App Store URL. tvOS and macOS bypass the presentation dependency and follow the direct
deep-link-first, App-Store-fallback flow immediately.

A custom `MoreAppsPresenting` implementation keeps `present(_:)` suspended until
its UI lifecycle ends. It dismisses that UI and returns `.dismissed` when its task
is cancelled, allowing catalog and filtering changes to remove stale presentation.

The `openedAppStore` event means the operating system accepted the URL handoff.
It cannot confirm that the product page loaded, the product is available in the
current storefront, or the app was installed.

## Events and privacy

Set `onEvent` to receive `impression`, `selected`, open-result, and loading-failure
events. An impression requires the card to intersect the window and every
clipping ancestor, including host scroll views. An impression is emitted at
most once per app in a data session, even when a card leaves the screen and
reappears. Replacing the app list or successfully loading a provider begins
a new session. A failed load preserves it.

On macOS, cards keep observing visibility while attached to a window, even
after recording an impression. The same visibility state controls icon loading.

On iOS and tvOS, UIKit stops observing a row's hosts once all its apps have
recorded an impression. Observation resumes when a new session or a higher
item limit introduces unseen cards. Scene-backed windows only
count impressions while foreground-active and recheck on scene activation.
Visibility is rechecked when
the row or an ancestor moves, transforms, changes its clipping or hidden state,
or crosses zero opacity. Rotated cards must have visible area after clipping.
During UIKit transitions, impressions use the displayed cell position and opacity.
Grouped transitions use the same visibility checks. Paused and completed effects
stop polling. Changing a host layer's `beginTime`, `timeOffset`, or `speed`
triggers a fresh check. A fully transparent observed host without an opacity
animation suspends checks until visibility changes.
A single perpetual effect is sampled for one cycle per app and registration.
Finite effects, including finite repeats, are sampled for up to 60 seconds
from first observation, including any start delay. Reaching this limit does
not restart other effects. Loops get a fresh cycle after a finite transition
ends within its budget, a host's return
from hidden or zero opacity, a host layer seek or speed change, or a viewport
change such as scrolling. For multiple loops, the extra sampling window
covers one joint cycle (periods rounded to milliseconds), with a minimum of
five seconds. Individual and joint sampling windows are capped at 60 seconds
including start delays. Reverse playback samples from the current position
and stops at the start boundary. A first overlap beyond this window
can be missed. Changing the set of loops or replacing one restarts the window.
Cards fully clipped by static geometry skip opacity-only polling.
If a recheck runs more than 0.05 seconds late while a card is being sampled,
as when the main thread stalls, sampling of all pending cards restarts so
that a skipped part of a cycle is sampled again;
this also renews the 60-second budget of finite effects. Such restarts stop
10 seconds after the first stall until the next viewport, host, app list,
scene activation or explicit refresh change.
Removing a loop gives the remaining effects a fresh cycle.
If an iOS host of the UIKit banner adds, replaces, or removes an animation directly on a layer
without changing a view property, call
`moreAppsView.refreshImpressions()` once immediately afterwards, not every frame.
The full screen has no such call.
Each call restarts animation sampling for cards that have not yet recorded
an impression. Previously recorded impressions are preserved. A one-time
follow-up also checks paused layers after their presentation updates.
Call the same method if a container moves between scroll views without a
layout pass, so the row can reconnect to its new ancestors.

The callback is purely local. MoreAppsKit includes no analytics SDK, persists no
events to disk, collects no user data, and sends no analytics traffic. It retains
up to 100 undelivered events temporarily in memory until a handler can receive
them.

## Configuration

`MoreAppsConfiguration` controls the title, title visibility, empty-state hiding,
corner radius, card spacing, directional insets, result limit, subtitle visibility,
trusted custom deep-link schemes, selection behavior, and placeholder SF Symbol.
The iOS banner's card row hides when the space after horizontal insets cannot
fit the icon and its margins (84 pt). The row height and the
gap below the optional title collapse to zero. When space returns, the row
resizes for the current width and text size. If a UIKit host fixes the height
below the natural content height, the title and row scroll vertically together
inside the view. Cards still scroll horizontally.

The symbol remains during loading or after cancellation.
Missing or failed icons use the app's first
non-whitespace character when available. Cards show an App Store caption when
no permitted deep link exists and a valid store destination is available.
An open action indicates an eligible link, not a verified installation.
A `nil` title uses the package's English/Korean string catalog (`More Apps` /
`다른 앱 둘러보기`). Supply `title` to override localization.
Action captions and their cached measurements use the package language
selected at launch. Runtime language switching is not supported.

## SwiftUI

On iOS, the SwiftUI wrapper hosts a UIKit collection view.
On macOS, the same name refers to the native SwiftUI banner. It is not available on tvOS:

```swift
MoreAppsSwiftUIView(
  apps: apps,
  configuration: .default,
  onEvent: { print($0) }
)
```

The UIKit wrapper measures the row at the width proposed by SwiftUI. With
`hidesWhenEmpty` enabled, it reports zero height when filtering leaves no
apps and restores the row when the catalog has visible apps again. A finite
height proposal limits the viewport so large content scrolls inside the row.
Use `.fixedSize(horizontal: false, vertical: true)` to preserve the natural height.
The wrapper accepts an optional `MoreAppsPresenting` implementation when an iOS
SwiftUI host opts into platform presentation. Direct-open behavior does
not require a presenter.

## Public API overview

- `MoreApp`, `MoreAppDestination`, `MoreAppsPlatform`: Codable, hashable, sendable models.
- `MoreAppsFilter`: explicit pure filtering for custom catalog pipelines and tests.
- `MoreAppsProviding`, `StaticMoreAppsProvider`: core catalog sources.
- `RemoteJSONMoreAppsProvider`: Alamofire-backed catalog source in
  `MoreAppsKitNetworking`.
- `MoreAppsOpening`, `DefaultMoreAppsOpener`: testable system URL opening.
- `MoreAppsPresenting`, `DefaultMoreAppsPresenter`: testable iOS StoreKit
  presentation without expanding the URL opener's responsibility.
- `MoreAppsSelectionBehavior`: source-compatible direct opening or opt-in iOS StoreKit UI.
- `MoreAppsConfiguration`: presentation, empty-state, and trusted deep-link options.
- `MoreAppsImageLoader`: Alamofire HTTP loading, MIME validation, request coalescing,
  size-aware background decoding, and memory caching in `MoreAppsKitNetworking`.
- `MoreAppsImageLoading`: the core image-loading boundary used by UIKit and
  SwiftUI views without coupling them to Alamofire.
- `MoreAppsKitNetworking`: the optional Alamofire-backed product containing remote
  catalog and artwork implementations.
- `MoreAppsScreen`: full-screen SwiftUI catalog on iOS, tvOS and macOS.
- `MoreAppsScreenView`: UIKit catalog on iOS and tvOS.
- `MoreAppsView`: UIKit banner on iOS with `setApps`, `load`, `reload`,
  `onEvent` and `refreshImpressions()`. On macOS, use the native SwiftUI banner
  `MoreAppsView(apps:)` instead of the UIKit methods. Not available on tvOS.
- `MoreAppsSwiftUIView`: SwiftUI adapter on iOS, and a type alias
  for `MoreAppsView` on macOS. Not available on tvOS.

Every public declaration includes DocC documentation in source. Internal reducers,
cells, event envelopes, and caches remain implementation details.

Remote artwork responses are limited to 8 MiB. Requested decoded dimensions are
clamped to 4,096 pixels, and the decoded memory cache has a 32 MiB total budget.
Images whose actual decoded bitmap cost exceeds that budget are returned to the
caller but are not cached.

## Architecture and file roles

| Area | Responsibility |
| --- | --- |
| `Models` | Codable metadata, translated catalog text, platform destinations, events, pure filtering |
| `Data` | Provider protocol/client and static provider |
| `MoreAppsKitNetworking/Data` | Alamofire remote JSON provider and response validation |
| `Navigation` | URL-opening protocol, `UIApplication` and `NSWorkspace` implementations, dependency key |
| `Presentation` | iOS StoreKit overlay and presenter dependency key |
| `Feature` | TCA state, actions, effects, host environment dependency |
| `ImageLoading` | Core image-loading protocol; Alamofire implementation is in `MoreAppsKitNetworking` |
| `MoreAppsKitNetworking/ImageLoading` | Alamofire image bytes, MIME checks, in-flight sharing, memory caches |
| `UI` | Configuration, reusable card cell, diffable UIKit view, SwiftUI wrapper |
| `Mac` | Native SwiftUI banner, category shelves and keyboard focus |
| `Resources` | English and Korean string catalog, fixed first-screenshot `DefaultBackgrounds.json` |
| `Tests` | Swift Testing suites for filters, reducer effects, providers, and empty UI |

## Validation

The package is intended to be validated with Xcode 26 or newer:

```sh
xcrun swift-format lint --strict --recursive --parallel \
  --configuration .swift-format Package.swift Samples Sources Tests
xcodebuild -scheme MoreAppsKit -destination 'generic/platform=iOS' build
xcodebuild -scheme MoreAppsKit -destination 'generic/platform=tvOS' build
swift test  # macOS
```

Run the Swift Testing suites with the package scheme. Replace the simulator
names and OS versions below with an installed pair if needed:

```sh
xcodebuild -scheme MoreAppsKit-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' test
xcodebuild -scheme MoreAppsKit-Package \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=26.5' test
```

The test target imports `Testing` and uses `@Suite`, `@Test`, and `#expect`; it
does not define `XCTestCase` subclasses.
