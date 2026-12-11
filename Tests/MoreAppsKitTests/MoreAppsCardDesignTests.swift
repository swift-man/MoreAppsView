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

  #if os(tvOS)
    @Test
    func focusFitsCustomSpacingAndResetsForReuse() {
      for gap: CGFloat in [0, 12, 28, MoreAppsConfiguration.default.cardSpacing] {
        let scale = MoreAppsCardMetrics.focusScale(spacing: gap, reduceMotion: false)
        #expect((scale - 1) * MoreAppsCardMetrics.width <= gap)
        #expect(MoreAppsCardMetrics.focusScale(spacing: gap, reduceMotion: true) == 1)
      }
      let cell = MoreAppCardCell(frame: .zero)
      cell.applyFocus(true)
      #expect(cell.contentView.layer.borderWidth > 0)
      #expect(cell.layer.shadowOpacity > 0)
      cell.prepareForReuse()
      #expect(cell.contentView.layer.borderWidth == 0)
      #expect(cell.layer.shadowOpacity == 0)
      #expect(cell.transform == .identity)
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
