//
//  MoreAppsScreenTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import ComposableArchitecture
import MoreAppsKit
import Testing
import UIKit

@testable import MoreAppsKitCore

@MainActor
@Suite(.serialized)
struct MoreAppsScreenTests {
  @Test
  func failedRetryAfterEmptySuccessKeepsSessionButChangesStatus() async {
    var state = MoreAppsFeature.State(maximumNumberOfItems: nil)
    state.dataSessionID = 1
    state.nextLoadID = 2
    state.activeLoadID = 2
    state.isLoading = true
    let store = TestStore(initialState: state) { MoreAppsFeature() }
    await store.send(.loadFailed(id: 2, message: "Offline")) {
      $0.isLoading = false
      $0.activeLoadID = nil
      $0.lastLoadFailed = true
      $0.nextEventID = 1
      $0.pendingEvents = [.init(id: 1, event: .loadingFailed(message: "Offline"))]
    }
    await store.send(.setApps([])) {
      $0.lastLoadFailed = false
      $0.dataSessionID = 2
    }
  }

  private final class NoNetwork: MoreAppsImageLoading, MoreAppsOpening {
    func image(for url: URL) async throws -> UIImage { throw URLError(.unsupportedURL) }
    func image(for url: URL, maximumPixelSize: Int) async throws -> UIImage { throw URLError(.unsupportedURL) }
    func open(_ url: URL) async -> Bool { false }
  }

  #if os(iOS)
    private final class CoveredHost: UIViewController {
      let modal = UIViewController()
      override var presentedViewController: UIViewController? { modal }
    }

    @Test
    func coveredScreenSuppressesStoreFallback() async {
      let host = CoveredHost()
      let screen = UIView()
      host.view.addSubview(screen)
      let presenter = DefaultMoreAppsPresenter()
      presenter.presentingView = screen
      let app = TestFixtures.app()
      let result = await presenter.present(
        .init(app: app, destination: app.destinations[0], appStoreIdentifier: "100"))
      #expect(result == .dismissed)
    }
  #endif

  @Test(arguments: ["item-119", "missing"])
  func initialTargetIsAppliedOnlyOnce(_ target: String) async throws {
    let apps = (0..<120).map { index in
      var app = TestFixtures.app(id: "item-\(index)", platforms: [.current])
      let group = index / 4
      app.category = MoreAppsCategory(id: "\(group)", title: ["en": "Section \(group)"], sortOrder: group)
      return app
    }
    let client = NoNetwork()
    let screen = MoreAppsScreenView(
      provider: StaticMoreAppsProvider(apps: apps + apps), focusedAppID: target,
      configuration: .default, imageLoader: client, opener: client)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 520, height: 440))
    screen.frame = window.bounds
    window.addSubview(screen)
    window.isHidden = false
    defer { window.isHidden = true }
    let viewport = try #require(screen.subviews.compactMap { $0 as? UIScrollView }.first)
    for _ in 0..<100 where viewport.isHidden {
      try await Task.sleep(for: .milliseconds(10))
    }
    screen.layoutIfNeeded()
    let shelves = viewport.subviews.flatMap(\.subviews).compactMap { $0 as? MoreAppsShelf }
    #expect(shelves.count == 30)
    #expect(shelves.allSatisfy { $0.numberOfItems(inSection: 0) == 4 })
    #expect(shelves.filter(\.tracksViewport) == shelves.filter { $0.frame.intersects(viewport.bounds) })
    let last = try #require(shelves.last)
    if target == "missing" {
      #expect(screen.preferredFocusEnvironments.first === shelves.first)
      #expect(last.contentOffset.x == 0)
      #expect(viewport.contentOffset.y == 0)
      return
    }
    #expect(last.contentOffset.x > 0)
    #expect(viewport.contentOffset.y > 0)
    #expect(
      last.tracksViewport, "target: \(last.frame), viewport: \(viewport.bounds), content: \(viewport.contentSize)")
    #expect(shelves.first?.tracksViewport == false)
    #expect(shelves.first?.contentOffset.x == 0)
    #if os(tvOS)
      #expect(last.preferredID == target)
    #else
      let cell = try #require(last.cellForItem(at: IndexPath(item: 3, section: 0)))
      #expect(cell.contentView.layer.borderWidth > 0)
      let first = try #require(shelves.first)
      first.scrollViewWillBeginDragging(first)
      #expect(cell.contentView.layer.borderWidth == 0)
      #expect(!cell.accessibilityTraits.contains(.selected))
    #endif
    last.contentOffset = .zero
    viewport.contentOffset = .zero
    screen.setNeedsLayout()
    screen.layoutIfNeeded()
    #expect(!last.tracksViewport)
    #expect(shelves.first?.tracksViewport == true)
    #expect(last.contentOffset.x == 0)
    #expect(viewport.contentOffset.y == 0)
  }
}
