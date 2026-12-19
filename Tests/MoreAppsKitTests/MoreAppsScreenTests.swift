//
//  MoreAppsScreenTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKit
import Testing
import UIKit

@testable import MoreAppsKitCore

@MainActor
@Suite(.serialized)
struct MoreAppsScreenTests {
  private final class NoNetwork: MoreAppsImageLoading, MoreAppsOpening {
    func image(for url: URL) async throws -> UIImage { throw URLError(.unsupportedURL) }
    func image(for url: URL, maximumPixelSize: Int) async throws -> UIImage { throw URLError(.unsupportedURL) }
    func open(_ url: URL) async -> Bool { false }
  }

  @Test(arguments: ["item-11", "missing"])
  func initialTargetIsAppliedOnlyOnce(_ target: String) async throws {
    let apps = (0..<12).map { index in
      var app = TestFixtures.app(id: "item-\(index)", platforms: [.current])
      let group = index / 4
      app.category = MoreAppsCategory(id: "\(group)", title: ["en": "Section \(group)"], sortOrder: group)
      return app
    }
    let client = NoNetwork()
    let screen = MoreAppsScreenView(
      provider: StaticMoreAppsProvider(apps: apps), focusedAppID: target,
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
    let shelves = viewport.subviews.compactMap { $0 as? MoreAppsShelf }
    #expect(shelves.count == 3)
    let last = try #require(shelves.last)
    if target == "missing" {
      #expect(last.contentOffset.x == 0)
      #expect(viewport.contentOffset.y == 0)
      return
    }
    #expect(last.contentOffset.x > 0)
    #expect(viewport.contentOffset.y > 0)
    #expect(shelves.first?.contentOffset.x == 0)
    #if os(tvOS)
      #expect(last.preferredID == target)
    #else
      let cell = try #require(last.cellForItem(at: IndexPath(item: 3, section: 0)))
      #expect(cell.contentView.layer.borderWidth > 0)
    #endif
    last.contentOffset = .zero
    viewport.contentOffset = .zero
    screen.setNeedsLayout()
    screen.layoutIfNeeded()
    #expect(last.contentOffset.x == 0)
    #expect(viewport.contentOffset.y == 0)
  }
}
