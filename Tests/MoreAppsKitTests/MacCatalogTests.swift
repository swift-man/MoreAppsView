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
  struct MacCatalogTests {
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
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 700, height: 220),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.contentView = view
      defer { window.contentView = nil }
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(10))
      repeat {
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
      } while events.isEmpty && clock.now < deadline
      #expect(events == [.impression(appID: "desktop")])
    }
  }
#endif
