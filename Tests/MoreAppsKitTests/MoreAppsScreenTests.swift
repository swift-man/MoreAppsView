//
//  MoreAppsScreenTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import ComposableArchitecture
  import SwiftUI
  import Testing
  import UIKit

  @testable import MoreAppsKit
  @testable import MoreAppsKitCore

  @MainActor
  @Suite(.serialized)
  struct MoreAppsScreenTests {
    @Test
    func emptyErrorAndCachedStatesOfferDifferentActions() {
      let status = MoreAppsScreenStatus()
      status.update(.loading)
      #expect(status.retry.isHidden)
      status.update(.empty)
      #expect(status.retry.isHidden)
      status.update(.error)
      #expect(!status.retry.isHidden)
      let retry = status.retry.currentTitle
      status.update(.cached)
      #expect(!status.retry.isHidden)
      #expect(status.retry.currentTitle != retry)
      status.update(.refreshing)
      #expect(status.retry.isHidden)
      status.update(.hidden)
      #expect(status.isHidden)
    }

    @Test
    func cacheNoticeClearsOnlyAfterFreshSuccess() async {
      var state = MoreAppsFeature.State(maximumNumberOfItems: nil)
      state.activeLoadID = 1
      state.nextLoadID = 1
      let store = TestStore(initialState: state) { MoreAppsFeature() }
      await store.send(.cacheRestored(id: 1, apps: [])) {
        $0.activeLoadID = nil
        $0.dataSessionID = 1
        $0.showingCache = true
      }
      await store.send(.load(.init { [] })) {
        $0.isLoading = true
        $0.activeLoadID = 2
        $0.nextLoadID = 2
      }
      await store.receive({
        if case .loadSucceeded = $0 { return true }
        return false
      }) {
        $0.isLoading = false
        $0.activeLoadID = nil
        $0.dataSessionID = 2
        $0.showingCache = false
      }
    }

    #if os(iOS)
      @Test
      func compactRowsRevealNextCardAndFitActualText() throws {
        let store = Store(initialState: MoreAppsFeature.State(maximumNumberOfItems: nil)) { MoreAppsFeature() }
        func measure(_ apps: [MoreApp]) throws -> CGSize {
          let row = MoreAppsShelf(
            section: .init(title: nil, apps: apps), store: store,
            configuration: .default, loader: NoNetwork())
          _ = row.measure(width: 375, traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge))
          return try #require(row.collectionViewLayout as? UICollectionViewFlowLayout).itemSize
        }
        let short = TestFixtures.app(id: "a")
        let long = TestFixtures.app(id: "a longer name that wraps to another line")
        let single = try measure([short])
        let multiple = try measure([short, long])
        #expect(single.width == 343)
        #expect(375 - 16 - multiple.width - 12 == 28)
        #expect(multiple.height > single.height)
      }
    #endif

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

    #if os(tvOS)
      @Test
      func focusDelegateTracksCardChangesAndIgnoresFocusLeavingShelf() throws {
        let apps = ["first", "second"].map { TestFixtures.app(id: $0, platforms: [.tvOS]) }
        let store = Store(initialState: MoreAppsFeature.State(maximumNumberOfItems: nil)) {
          MoreAppsFeature()
        }
        let shelf = MoreAppsShelf(
          section: .init(title: nil, apps: apps), store: store, configuration: .default, loader: NoNetwork())
        let delegate = try #require(shelf.delegate)
        let first = IndexPath(item: 0, section: 0)
        let second = IndexPath(item: 1, section: 0)
        shelf.preferredID = "first"
        #expect(delegate.indexPathForPreferredFocusedView?(in: shelf) == first)
        var focused: [String] = []
        shelf.onFocus = { focused.append($0) }
        // UIKit owns focus contexts. Check delegate registration and exercise its index-path handler.
        #expect(delegate.responds(to: #selector(UICollectionViewDelegate.collectionView(_:didUpdateFocusIn:with:))))
        shelf.updateFocusedCard(at: second)
        #expect(focused == ["second"])
        #expect(shelf.preferredID == "second")
        #expect(delegate.indexPathForPreferredFocusedView?(in: shelf) == second)
        shelf.updateFocusedCard(at: nil)
        #expect(focused == ["second"])
        #expect(shelf.preferredID == "second")
      }

      @Test
      func focusedCardRequestsItsArtworkWithoutAHostBackground() async throws {
        let app = TestFixtures.app(
          id: "focused", platforms: [.tvOS], backgroundImageURL: TestFixtures.backgroundImageURL)
        let loader = ArtworkRecorder()
        let screen = MoreAppsScreenView(
          provider: StaticMoreAppsProvider(apps: [app]), configuration: .default, imageLoader: loader,
          opener: NoNetwork())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        screen.frame = window.bounds
        window.addSubview(screen)
        window.isHidden = false
        defer { window.isHidden = true }
        let viewport = try #require(screen.subviews.compactMap { $0 as? UIScrollView }.first)
        for _ in 0..<100 where viewport.isHidden {
          try await Task.sleep(for: .milliseconds(10))
        }
        screen.layoutIfNeeded()
        let shelf = try #require(viewport.subviews.flatMap(\.subviews).compactMap { $0 as? MoreAppsShelf }.first)
        #expect(loader.artwork.isEmpty)
        shelf.updateFocusedCard(at: IndexPath(item: 0, section: 0))
        for _ in 0..<100 where loader.artwork.isEmpty {
          try await Task.sleep(for: .milliseconds(10))
        }
        #expect(loader.artwork == [TestFixtures.backgroundImageURL])
      }

      @Test
      func failedArtworkIsRequestedAgainOnActivationAndWindowReturn() async throws {
        let app = TestFixtures.app(
          id: "focused", platforms: [.tvOS], backgroundImageURL: TestFixtures.backgroundImageURL)
        let loader = ArtworkRecorder()
        let screen = MoreAppsScreenView(
          provider: StaticMoreAppsProvider(apps: [app]), configuration: .default, imageLoader: loader,
          opener: NoNetwork())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        screen.frame = window.bounds
        window.addSubview(screen)
        window.isHidden = false
        defer { window.isHidden = true }
        let viewport = try #require(screen.subviews.compactMap { $0 as? UIScrollView }.first)
        for _ in 0..<100 where viewport.isHidden {
          try await Task.sleep(for: .milliseconds(10))
        }
        screen.layoutIfNeeded()
        let shelf = try #require(viewport.subviews.flatMap(\.subviews).compactMap { $0 as? MoreAppsShelf }.first)
        shelf.updateFocusedCard(at: IndexPath(item: 0, section: 0))
        func requests(_ count: Int) async throws -> Int {
          // The failed load settles a turn after its request is recorded.
          for _ in 0..<100 where loader.artwork.count < count {
            try await Task.sleep(for: .milliseconds(10))
          }
          try await Task.sleep(for: .milliseconds(50))
          return loader.artwork.count
        }
        #expect(try await requests(1) == 1)

        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        #expect(try await requests(2) == 2)

        screen.removeFromSuperview()
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        #expect(try await requests(3) == 2)

        window.addSubview(screen)
        #expect(try await requests(3) == 3)
      }

      @Test
      func titlesStayWhiteWhenArtworkComesAndGoes() {
        let title = MoreAppsTitleLabel()
        #expect(title.textColor == .white)
        title.showsBackdrop = true
        title.showsBackdrop = false
        #expect(title.textColor == .white)
      }

      @Test
      func swiftUIScreenReachesTheScreenEdges() async throws {
        let url = try #require(URL(string: "https://example.invalid/catalog.json"))
        let host = UIHostingController(
          rootView: MoreAppsScreen(url: url, focusedAppID: nil, makeProvider: { _ in StaticMoreAppsProvider(apps: []) })
        )
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 60, left: 80, bottom: 60, right: 80)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        func mounted(in view: UIView) -> MoreAppsScreenView? {
          if let match = view as? MoreAppsScreenView { return match }
          return view.subviews.lazy.compactMap(mounted).first
        }
        var screen: MoreAppsScreenView?
        for _ in 0..<200 where screen?.window == nil {
          host.view.setNeedsLayout()
          host.view.layoutIfNeeded()
          screen = mounted(in: host.view)
          try await Task.sleep(for: .milliseconds(10))
        }
        let view = try #require(screen)
        host.view.layoutIfNeeded()
        #expect(view.safeAreaInsets.left >= 80)
        #expect(view.convert(view.bounds, to: window) == window.bounds)
      }

      @MainActor
      private final class ArtworkRecorder: MoreAppsImageLoading {
        var artwork: [URL] = []
        func image(for url: URL) async throws -> UIImage { throw URLError(.unsupportedURL) }
        func image(for url: URL, maximumPixelSize: Int) async throws -> UIImage {
          if maximumPixelSize == 1_920 { artwork.append(url) }
          throw URLError(.unsupportedURL)
        }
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
#endif
