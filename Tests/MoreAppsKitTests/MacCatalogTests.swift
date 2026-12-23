//
//  MacCatalogTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import ComposableArchitecture
  import SwiftUI
  import Testing

  @testable import MoreAppsKit
  @testable import MoreAppsKitCore
  @testable import MoreAppsNetworking

  @MainActor
  @Suite(.serialized)
  struct MacCatalogTests {
    // A command-line test host doesn't own the desktop. Simulate occlusion
    // independently of real window ordering and scroll clipping.
    private final class TestWindow: NSWindow {
      var covered = true {
        didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
      }
      override var occlusionState: NSWindow.OcclusionState { covered ? [] : [.visible] }
    }
    @Test
    func sharedDocumentUsesMacDestinationAndSkipsOverlay() async throws {
      let data = Data(
        """
        {"version":1,"categories":[{"id":"work","title":{"en":"Work"},"sortOrder":1}],"apps":[
          {"id":"shared","bundleIdentifier":"example.shared","name":"Shared","sortOrder":1,
          "categoryID":"work","destinations":[
            {"platform":"iOS","appStoreURL":"https://apps.apple.com/app/id100"},
            {"platform":"macOS","appStoreURL":"https://apps.apple.com/app/id300","deepLinkURL":"sample://home"}]},
          {"id":"tv","bundleIdentifier":"example.tv","name":"TV","sortOrder":2,
          "destinations":[{"platform":"tvOS","appStoreURL":"https://apps.apple.com/app/id200"}]}
        ]}
        """.utf8)
      let catalog = try JSONDecoder().decode(MoreAppsCatalog.self, from: data)
      #expect(MoreAppsPlatform.current == .macOS)
      var opened: [URL] = []
      let store = Store(
        initialState: MoreAppsFeature.State(
          maximumNumberOfItems: nil, allowedCustomDeepLinkSchemes: ["sample"], selectionBehavior: .platformPresentation
        )
      ) {
        MoreAppsFeature()
      } withDependencies: {
        $0.moreAppsEnvironment = .init(platform: .current, bundleIdentifier: nil)
        $0.moreAppsOpen = MoreAppsOpenClient { url in
          opened.append(url)
          return url.scheme == "https"
        }
        $0.moreAppsPresentation = MoreAppsPresentationClient { _ in
          Issue.record("macOS must not request an iOS overlay")
          return .failed
        }
      }
      await store.send(.load(.init(fetch: { catalog.apps }))).finish()
      #expect(store.apps.map(\.id) == ["shared"])
      #expect(MoreAppsSection.grouped(store.apps, preferences: ["en"]).first?.title == "Work")
      await store.send(.selected(appID: "shared")).finish()
      #expect(opened.map(\.absoluteString) == ["sample://home", "https://apps.apple.com/app/id300"])
      #expect(store.pendingEvents.last?.event == .openedAppStore(appID: "shared"))
    }

    @Test
    func bannerFiltersBeforeRenderingAndDeliversImpression() async throws {
      _ = NSApplication.shared
      let apps = [TestFixtures.app(id: "phone"), TestFixtures.app(id: "desktop", platforms: [.macOS])]
      var events: [MoreAppsEvent] = []
      let view = NSHostingView(rootView: MoreAppsView(apps: apps) { events.append($0) })
      let window = TestWindow(
        contentRect: NSRect(x: 0, y: 0, width: 700, height: 220),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.orderOut(nil); window.contentView = nil }
      try await wait(view) { view.fittingSize.height > 0 }
      #expect(events.isEmpty)
      window.center()
      window.orderFrontRegardless()
      try await wait(view) { window.isVisible }
      #expect(events.isEmpty)
      window.covered = false
      try await wait(view) { !events.isEmpty }
      #expect(events == [.impression(appID: "desktop")])
      view.rootView = MoreAppsView(apps: [TestFixtures.app(id: "desktop", platforms: [.macOS], sortOrder: 2)]) {
        events.append($0)
      }
      try await wait(view) { events.count >= 2 }
      #expect(events == Array(repeating: .impression(appID: "desktop"), count: 2))
    }

    @Test
    func transparentHostSuppressesVisibilityUntilRevealed() async throws {
      _ = NSApplication.shared
      let frame = NSRect(x: 0, y: 0, width: 300, height: 120)
      let window = TestWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      let host = NSView(frame: frame)
      let probe = MacCardVisibility.Probe(frame: frame)
      var reports: [Bool] = []
      probe.report = { reports.append($0) }
      host.alphaValue = 0
      host.addSubview(probe)
      window.contentView = host
      defer { window.orderOut(nil); window.contentView = nil }
      window.orderFrontRegardless()
      window.covered = false
      try await wait(host) { !reports.isEmpty }
      try #require(reports == [false])
      host.alphaValue = 1
      try await wait(host) { reports.last == true }
      host.alphaValue = 0
      try await wait(host) { reports.last == false }
      #expect(reports == [false, true, false])
    }

    @Test
    func destinationCaptionMatchesAllowedRoutes() throws {
      let allowed = MoreAppsConfiguration(allowedCustomDeepLinkSchemes: ["sample"])
      let both = TestFixtures.app(platforms: [.macOS])
      let invalid = try #require(URL(string: "https://example.invalid/app"))
      let noStore = TestFixtures.app(platforms: [.macOS], appStoreURL: invalid)
      let storeOnly = MoreAppsCardCaption.resolve(for: both, configuration: .default)
      let fallback = MoreAppsCardCaption.resolve(for: both, configuration: allowed)
      let appOnly = MoreAppsCardCaption.resolve(for: noStore, configuration: allowed)
      let unavailable = MoreAppsCardCaption.resolve(for: noStore, configuration: .default)
      #expect(storeOnly.available && fallback.available && appOnly.available)
      #expect(storeOnly.action != fallback.action)
      #expect(fallback.action == appOnly.action)
      #expect(Set([storeOnly.hint, fallback.hint, appOnly.hint].compactMap { $0 }).count == 3)
      #expect(!unavailable.available)
      #expect(unavailable.hint == nil)
    }

    @Test
    func movingAncestorRechecksVisibilityWithoutLayout() async throws {
      _ = NSApplication.shared
      let frame = NSRect(x: 0, y: 0, width: 300, height: 120)
      let window = TestWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      let clip = NSView(frame: frame)
      clip.clipsToBounds = true
      let host = NSView(frame: frame.offsetBy(dx: 400, dy: 0))
      let probe = MacCardVisibility.Probe(frame: frame)
      var reports: [Bool] = []
      probe.report = { reports.append($0) }
      host.addSubview(probe)
      clip.addSubview(host)
      window.contentView = clip
      defer { window.orderOut(nil); window.contentView = nil }
      window.orderFrontRegardless()
      window.covered = false
      try await wait(clip) { !reports.isEmpty }
      try #require(reports == [false])
      host.setFrameOrigin(.zero)
      try await wait(clip, layout: false) { reports.last == true }
      clip.setBoundsOrigin(NSPoint(x: 400, y: 0))
      try await wait(clip, layout: false) { reports.last == false }
      #expect(reports == [false, true, false])
    }

    @Test(arguments: [false, true])
    func hiddenHostAndReparentingUpdateVisibility(moveAncestor: Bool) async throws {
      _ = NSApplication.shared
      let frame = NSRect(x: 0, y: 0, width: 300, height: 120)
      let window = TestWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
      let host = NSView(frame: frame)
      let other = NSView(frame: frame)
      let probe = MacCardVisibility.Probe(frame: frame)
      var reports: [Bool] = []
      probe.report = { reports.append($0) }
      host.isHidden = true
      other.alphaValue = 0
      let movedView = moveAncestor ? NSView(frame: frame) : probe
      if moveAncestor { movedView.addSubview(probe) }
      host.addSubview(movedView)
      window.contentView?.addSubview(host)
      window.contentView?.addSubview(other)
      defer { window.orderOut(nil); window.contentView = nil }
      window.orderFrontRegardless()
      window.covered = false
      try await wait(host) { !reports.isEmpty }
      try #require(reports == [false])
      host.isHidden = false
      try await wait(host) { reports.last == true }
      host.isHidden = true
      try await wait(host) { reports.last == false }
      other.addSubview(movedView)
      other.alphaValue = 1
      try await wait(other, layout: false) { reports.last == true }
      other.alphaValue = 0
      try await wait(other, layout: false) { reports.last == false }
      #expect(reports == [false, true, false, true, false])
    }

    @Test
    func failedIconRetriesInNewSession() async throws {
      _ = NSApplication.shared
      let loader = Loader()
      let url = try #require(URL(string: "https://example.invalid/icon.png"))
      func banner(_ order: Int) -> MoreAppsView {
        let app = MoreApp(
          id: "desktop", bundleIdentifier: "sample.desktop", name: "Desktop", iconURL: url,
          destinations: [.init(platform: .macOS, appStoreURL: TestFixtures.iOSStoreURL)], sortOrder: order)
        return MoreAppsView(apps: [app], imageLoader: loader)
      }
      let view = NSHostingView(rootView: banner(1))
      let window = TestWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 220),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.orderOut(nil); window.contentView = nil }
      window.orderFrontRegardless()
      window.covered = false
      try await wait(view) { !loader.requests.isEmpty }
      view.rootView = banner(2)
      try await wait(view) { loader.requests.count >= 2 }
      #expect(loader.requests == [url, url])
    }

    @Test
    func bannerCardsShareOneHeight() async throws {
      _ = NSApplication.shared
      // Each card sizes its visibility probe to the card itself.
      func probes(in element: NSView) -> [MacCardVisibility.Probe] {
        if let probe = element as? MacCardVisibility.Probe { return [probe] }
        return element.subviews.flatMap { probes(in: $0) }
      }
      let name = "A name long enough to wrap onto a second line"
      let subtitle = "A subtitle that also wraps onto two lines"
      func heights(tallOrder: Int, subtitles: Bool = true) async throws -> [CGFloat] {
        let apps = [
          MoreApp(
            id: "tall", bundleIdentifier: "sample.tall", name: name, subtitle: subtitle,
            destinations: [.init(platform: .macOS, appStoreURL: TestFixtures.iOSStoreURL)], sortOrder: tallOrder),
          MoreApp(
            id: "short", bundleIdentifier: "sample.short", name: "Short",
            destinations: [.init(platform: .macOS, appStoreURL: TestFixtures.iOSStoreURL)], sortOrder: 2),
        ]
        let view = NSHostingView(
          rootView: MoreAppsView(apps: apps, configuration: .init(showsSubtitle: subtitles), imageLoader: Loader()))
        let window = TestWindow(
          contentRect: NSRect(x: 0, y: 0, width: 700, height: 260),
          styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.orderOut(nil); window.contentView = nil }
        window.orderFrontRegardless()
        try await wait(view) { probes(in: view).count == apps.count }
        return probes(in: view).map(\.frame.height)
      }
      let tallFirst = try await heights(tallOrder: 1)
      let shortFirst = try await heights(tallOrder: 3)
      #expect(tallFirst.allSatisfy { $0 > 0 && $0 == tallFirst[0] })
      // A lazy row must not size itself from a shorter leading card.
      #expect(shortFirst == tallFirst)
      // The reserved height must still hold the tall card's text. Measure the card's
      // own text column at its widest: the card less its padding, icon and spacing.
      let column = MacAppCard.width - 2 * MacAppCard.padding - MacAppCard.iconSize - MacAppCard.spacing
      let text = NSHostingView(
        rootView: MacAppCardText(
          name: name, subtitle: subtitle, reservesSubtitle: true, action: "App Store", available: true
        )
        .content.frame(width: column, alignment: .leading))
      // Wrapped lines can measure a fraction taller than reserved ones.
      #expect(tallFirst[0] >= text.fittingSize.height + 2 * MacAppCard.padding - 1)
      let withoutSubtitles = try await heights(tallOrder: 1, subtitles: false)
      #expect(withoutSubtitles[0] < tallFirst[0])
    }

    @Test(arguments: [false, true])
    func headingStartsOnTheCardEdge(catalog: Bool) async throws {
      _ = NSApplication.shared
      var configuration = MoreAppsConfiguration.default
      configuration.contentInsets = .init(top: 8, leading: 44, bottom: 8, trailing: 6)
      let apps = [TestFixtures.app(id: "desktop", platforms: [.macOS])]
      let root =
        catalog
        ? MoreAppsView(
          provider: StaticMoreAppsProvider(apps: apps), focusedAppID: nil, configuration: configuration,
          imageLoader: Loader(), onEvent: nil)
        : MoreAppsView(apps: apps, configuration: configuration, imageLoader: Loader())
      let view = NSHostingView(rootView: root)
      let window = TestWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.orderOut(nil); window.contentView = nil }
      window.orderFrontRegardless()
      func probe(in element: NSView) -> MacCardVisibility.Probe? {
        (element as? MacCardVisibility.Probe) ?? element.subviews.lazy.compactMap { probe(in: $0) }.first
      }
      try await wait(view) { probe(in: view) != nil }
      let card = try #require(probe(in: view))
      let frame = card.convert(card.bounds, to: view)
      // SwiftUI text has no AppKit view. Find the heading's ink in a rendering instead.
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
      let top = view.isFlipped ? frame.minY : view.bounds.height - frame.maxY
      let rows = 0..<Int((top * scale).rounded(.down))
      let ink = (0..<bitmap.pixelsWide).first { x in
        rows.contains { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.5 }
      }
      let start = CGFloat(try #require(ink)) / scale
      // Glyphs keep a small side bearing inside the text's frame.
      #expect(abs(start - frame.minX) <= 3)
    }

    private actor RetryProvider: MoreAppsProviding {
      private(set) var attempts = 0

      func fetchApps() async throws -> [MoreApp] {
        attempts += 1
        if attempts == 1 { throw URLError(.notConnectedToInternet) }
        return [TestFixtures.app(id: "recovered", platforms: [.macOS])]
      }
    }

    // A command-line host doesn't reliably expose SwiftUI accessibility children.
    // Bridge the real button action to AppKit without relying on localized labels.
    private struct RetryStyle: PrimitiveButtonStyle {
      func makeBody(configuration: Configuration) -> some View {
        RetryButton(configuration: configuration)
      }

      struct RetryButton: NSViewRepresentable {
        let configuration: PrimitiveButtonStyleConfiguration

        final class Button: NSButton {
          var trigger: (() -> Void)?
          @objc func press() { trigger?() }
        }

        func makeNSView(context: Context) -> Button {
          let button = Button()
          button.title = "Retry"
          button.target = button
          button.action = #selector(Button.press)
          return button
        }

        func updateNSView(_ button: Button, context: Context) {
          button.trigger = { configuration.trigger() }
        }
      }
    }

    @Test
    func retryAfterCallbackChangeUsesOriginalProvider() async throws {
      _ = NSApplication.shared
      let original = RetryProvider()
      let replacement = RetryProvider()
      let loader = Loader()
      var initial: [MoreAppsEvent] = []
      var updated: [MoreAppsEvent] = []
      func screen(_ provider: RetryProvider, id: Int, receive: @escaping (MoreAppsEvent) -> Void) -> some View {
        MoreAppsView(
          provider: provider, focusedAppID: nil, configuration: .default,
          imageLoader: loader, onEvent: receive
        ).buttonStyle(RetryStyle()).id(id)
      }
      let view = NSHostingView(rootView: screen(original, id: 1) { initial.append($0) })
      let window = TestWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.orderOut(nil); window.contentView = nil }
      window.center()
      window.orderFrontRegardless()
      window.covered = false
      let failure = MoreAppsEvent.loadingFailed(message: URLError(.notConnectedToInternet).localizedDescription)
      try await wait(view) { !initial.isEmpty }
      view.rootView = screen(replacement, id: 1) { updated.append($0) }
      view.layoutSubtreeIfNeeded()
      // The failed, empty catalog has exactly one action: Retry.
      func button(in element: NSView) -> RetryStyle.RetryButton.Button? {
        if let button = element as? RetryStyle.RetryButton.Button { return button }
        for child in element.subviews {
          if let match = button(in: child) { return match }
        }
        return nil
      }
      try await wait(view) { button(in: view) != nil }
      let retry = try #require(button(in: view))
      try #require(retry.sendAction(retry.action, to: retry.target))
      try await wait(view) { !updated.isEmpty }
      #expect(updated == [.impression(appID: "recovered")])
      #expect(initial == [failure])
      #expect(await original.attempts == 2)
      #expect(await replacement.attempts == 0)

      view.rootView = screen(replacement, id: 2) { updated.append($0) }
      try await wait(view) { updated.last == failure }
      #expect(await replacement.attempts == 1)
    }

    private final class Loader: MoreAppsImageLoading {
      var requests = [URL]()
      func image(for url: URL) async throws -> CGImage {
        requests.append(url)
        throw URLError(.badServerResponse)
      }
      func image(for url: URL, maximumPixelSize: Int) async throws -> CGImage { try await image(for: url) }
    }

    @Test
    func distantTargetAndLoaderReplacement() async throws {
      _ = NSApplication.shared
      let apps = (0..<100).map { index in
        var app = MoreApp(
          id: "app-\(index)", bundleIdentifier: "sample.\(index)", name: "App \(index)",
          iconURL: URL(string: "https://example.invalid/\(index).png"),
          destinations: [.init(platform: .macOS, appStoreURL: TestFixtures.iOSStoreURL)], sortOrder: index)
        let row = index / 10
        app.category = MoreAppsCategory(id: "row-\(row)", title: ["en": "Row \(row)"], sortOrder: row)
        return app
      }
      let first = Loader()
      let second = Loader()
      var events: [MoreAppsEvent] = []
      func screen(_ loader: Loader) -> MoreAppsView {
        MoreAppsView(
          provider: StaticMoreAppsProvider(apps: apps), focusedAppID: "app-99",
          configuration: .default, imageLoader: loader, onEvent: { events.append($0) })
      }
      let view = NSHostingView(rootView: screen(first))
      let window = TestWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.orderOut(nil); window.contentView = nil }
      window.center()
      window.orderFrontRegardless()
      window.covered = false
      let target = try #require(apps.last?.iconURL)
      do {
        try await wait(view) { first.requests.contains(target) && events.contains(.impression(appID: "app-99")) }
      } catch {
        Issue.record("Target not reached. Visible events: \(events), requests: \(first.requests)")
        return
      }
      #expect(first.requests.count < 10)
      #expect(!events.contains(.impression(appID: "app-50")))
      view.rootView = screen(second)
      try await wait(view) { second.requests.contains(target) }
      #expect(events.filter { $0 == .impression(appID: "app-99") }.count == 1)
    }

    private func wait(_ view: NSView, layout: Bool = true, until ready: () -> Bool) async throws {
      let deadline = ContinuousClock.now.advanced(by: .seconds(10))
      while !ready() {
        guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
        if layout { view.layoutSubtreeIfNeeded() }
        try await Task.sleep(for: .milliseconds(20))
      }
    }
  }
#endif
