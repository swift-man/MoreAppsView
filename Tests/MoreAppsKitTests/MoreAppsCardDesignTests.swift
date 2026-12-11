//
//  MoreAppsCardDesignTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKit
import MoreAppsNetworking
import Testing
import UIKit

@testable import MoreAppsKitCore

@MainActor
struct MoreAppsCardDesignTests {
  private func labels(in view: UIView) -> [UILabel] {
    if let label = view as? UILabel { return [label] }
    return view.subviews.flatMap { labels(in: $0) }
  }

  @Test
  func storeOnlyCardShowsInitialAndSameActionForVoiceOver() throws {
    let cell = MoreAppCardCell(frame: .zero)
    cell.configure(
      with: TestFixtures.app(id: "한글", platforms: [.current]),
      configuration: .default,
      imageLoader: MoreAppsImageLoader.shared
    )
    let visible = labels(in: cell).filter { !$0.isHidden }
    let initial = try #require(visible.first { $0.text == "한" })
    #expect(visible.contains { $0.text == "App Store" })
    #expect(cell.accessibilityLabel?.contains("App Store") == true)
    cell.prepareForReuse()
    #expect(initial.text == nil)
  }

  @Test
  func unavailableAndDeepLinkOnlyCardsDoNotAdvertiseTheStore() throws {
    let cell = MoreAppCardCell(frame: .zero)
    let app = TestFixtures.app(
      platforms: [.current], appStoreURL: try #require(URL(string: "https://example.org"))
    )
    cell.configure(with: app, configuration: .default, imageLoader: MoreAppsImageLoader.shared)
    #expect(cell.accessibilityTraits.contains(.notEnabled))
    #expect(cell.accessibilityHint == nil)
    cell.configure(
      with: app,
      configuration: .init(allowedCustomDeepLinkSchemes: ["sample"], selectionBehavior: .platformPresentation),
      imageLoader: MoreAppsImageLoader.shared
    )
    #expect(!cell.accessibilityTraits.contains(.notEnabled))
    #expect(cell.accessibilityHint == String(localized: "more_apps_app_only_hint", bundle: .module))
    let action = String(localized: "more_apps_open_action", bundle: .module)
    #expect(labels(in: cell).contains { $0.text == action })
  }

  #if os(tvOS)
    @Test
    func focusFitsCustomSpacingAndResetsForReuse() {
      for gap: CGFloat in [0, 12, 28, MoreAppsConfiguration.default.cardSpacing] {
        let scale = MoreAppsCardMetrics.focusScale(spacing: gap, reduceMotion: false)
        #expect((scale - 1) * MoreAppsCardMetrics.width <= gap)
        #expect(MoreAppsCardMetrics.focusScale(spacing: gap, reduceMotion: true) == 1)
      }
      let cell = MoreAppCardCell(frame: .zero)
      cell.configure(
        with: TestFixtures.app(platforms: [.tvOS]), configuration: .default,
        imageLoader: MoreAppsImageLoader.shared
      )
      cell.applyFocus(true, reduceMotion: false)
      #expect(cell.transform != .identity)
      #expect(cell.contentView.layer.borderWidth > 0)
      #expect(cell.layer.shadowOpacity > 0)
      cell.prepareForReuse()
      #expect(cell.contentView.layer.borderWidth == 0)
      #expect(cell.layer.shadowOpacity == 0)
      #expect(cell.transform == .identity)
    }

    @Test
    func releasedBackgroundRestoresTitleWithoutExplicitDetach() async throws {
      let view = MoreAppsView()
      let title = try #require(view.subviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
      var background: MoreAppsFocusedBackgroundView? = MoreAppsFocusedBackgroundView()
      view.focusedBackgroundView = background
      #expect(title.showsBackdrop)
      background = nil
      #expect(view.focusedBackgroundView == nil)
      for _ in 0..<100 where title.showsBackdrop { await Task.yield() }
      #expect(!title.showsBackdrop)
      #expect(title.textColor == .label)
    }

    @Test
    func backdropFollowsBackgroundAttachment() throws {
      let view = MoreAppsView()
      let background = MoreAppsFocusedBackgroundView()
      let title = try #require(view.subviews.compactMap { $0 as? MoreAppsTitleLabel }.first)
      view.focusedBackgroundView = background
      #expect(title.showsBackdrop)
      #expect(title.textColor == .white)
      view.focusedBackgroundView = nil
      #expect(!title.showsBackdrop)
      #expect(title.textColor == .label)
    }
  #else
    @Test
    func narrowCardFitsInsetsAndAdaptsWhenResized() throws {
      let metrics = MoreAppsCardMetrics(
        traits: UITraitCollection(preferredContentSizeCategory: .large),
        availableWidth: 180 - 32, showsSubtitle: true
      )
      #expect(metrics.size.width == 148)
      #expect(metrics.stacked)
      let cell = MoreAppCardCell(frame: CGRect(origin: .zero, size: metrics.size))
      cell.configure(
        with: TestFixtures.app(), configuration: .default, imageLoader: MoreAppsImageLoader.shared
      )
      let stack = try #require(cell.contentView.subviews.compactMap { $0 as? UIStackView }.first)
      #expect(stack.axis == .vertical)
      cell.bounds.size.width = 340
      cell.setNeedsLayout()
      cell.layoutIfNeeded()
      #expect(stack.axis == .horizontal)
    }

    @Test
    func accessibilityLayoutUsesAvailableWidthAndMoreTitleLines() {
      let standard = MoreAppsCardMetrics(
        traits: UITraitCollection(preferredContentSizeCategory: .large),
        availableWidth: 358, showsSubtitle: true
      )
      let large = MoreAppsCardMetrics(
        traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge),
        availableWidth: 358, showsSubtitle: true
      )
      #expect(!standard.stacked)
      #expect(large.stacked)
      #expect(large.nameLines > standard.nameLines)
      #expect(large.subtitleLines == 3)
      #expect(large.size.width == 358)
      #expect(large.size.height > standard.size.height)
    }
  #endif
}
