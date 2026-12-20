//
//  MoreAppsScreenIdentityTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import SwiftUI
  import Testing
  import UIKit

  @testable import MoreAppsKit
  @testable import MoreAppsKitCore

  @MainActor
  struct MoreAppsScreenIdentityTests {
    private actor Catalog: MoreAppsProviding {
      private(set) var requests = 0

      func fetchApps() async throws -> [MoreApp] {
        requests += 1
        return (0..<8).map { TestFixtures.app(id: "item-\($0)", platforms: [.current]) }
      }
    }

    private func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
      if let match = view as? T { return match }
      for child in view.subviews {
        if let match = find(type, in: child) { return match }
      }
      return nil
    }

    @Test
    func changingOnlyFocusReloadsOnceWhileReplacingCallbackPreservesPosition() async throws {
      let catalog = Catalog()
      let url = try #require(URL(string: "https://example.invalid/catalog.json"))
      func screen(_ id: String, handler: ((MoreAppsEvent) -> Void)? = nil) -> MoreAppsScreen {
        MoreAppsScreen(url: url, focusedAppID: id, onEvent: handler, makeProvider: { _ in catalog })
      }

      var previous: [MoreAppsEvent] = []
      let host = UIHostingController(rootView: screen("item-0") { previous.append($0) })
      host.safeAreaRegions = []
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 520, height: 600))
      window.rootViewController = host
      window.isHidden = false
      defer { window.isHidden = true }

      func mountedScreen(excluding old: MoreAppsScreenView? = nil) async throws -> MoreAppsScreenView {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(60))
        repeat {
          host.view.setNeedsLayout()
          host.view.layoutIfNeeded()
          if let current = find(MoreAppsScreenView.self, in: host.view),
            current !== old, current.window === window,
            let row = find(MoreAppsShelf.self, in: current), row.bounds.width > 0
          {
            row.layoutIfNeeded()
            return current
          }
          try await Task.sleep(for: .milliseconds(10))
        } while clock.now < deadline
        throw Timeout.screenNotMounted(replacing: old != nil, requests: await catalog.requests)
      }

      let first = try await mountedScreen()
      let row = try #require(find(MoreAppsShelf.self, in: first))
      #expect(await catalog.requests == 1)
      row.scrollToItem(at: IndexPath(item: 3, section: 0), at: .centeredHorizontally, animated: false)
      let position = row.contentOffset
      #expect(position.x > 0)

      var received: [MoreAppsEvent] = []
      let handler: (MoreAppsEvent) -> Void = { received.append($0) }
      host.rootView = screen("item-0", handler: handler)
      let updated = try await mountedScreen()
      #expect(updated === first)
      let current = try #require(find(MoreAppsShelf.self, in: updated))
      #expect(current === row)
      #expect(current.contentOffset == position)
      let path = IndexPath(item: 7, section: 0)
      let event = MoreAppsEvent.impression(appID: "item-7")
      #expect(!current.indexPathsForVisibleItems.contains(path))
      current.scrollToItem(at: path, at: .centeredHorizontally, animated: false)
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(10))
      repeat {
        current.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(10))
      } while !received.contains(event) && clock.now < deadline
      #expect(received.filter { $0 == event }.count == 1)
      #expect(!previous.contains(event))
      #expect(await catalog.requests == 1)

      host.rootView = screen("item-7", handler: handler)
      let replacement = try await mountedScreen(excluding: first)
      let newRow = try #require(find(MoreAppsShelf.self, in: replacement))
      #expect(newRow.indexPathsForVisibleItems.contains(path))
      #if os(tvOS)
        #expect(newRow.preferredID == "item-7")
      #else
        let target = try #require(newRow.cellForItem(at: path))
        #expect(target.accessibilityTraits.contains(.selected))
      #endif
      #expect(await catalog.requests == 2)
    }

    private enum Timeout: Error {
      case screenNotMounted(replacing: Bool, requests: Int)
    }
  }
#endif
