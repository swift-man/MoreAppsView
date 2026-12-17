//
//  MoreAppCardFocusLayoutTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/17/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(tvOS)
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  @MainActor
  struct MoreAppCardFocusLayoutTests {
    // Package tests have no active tvOS scene. Supply only the Focus Engine's
    // state; the cell still runs its own configuration and layout code.
    private final class FocusedCell: MoreAppCardCell {
      override var isFocused: Bool { true }
    }

    private final class UnusedLoader: MoreAppsImageLoading {
      func image(for url: URL) async throws -> UIImage {
        Issue.record("The focus fixture has no artwork")
        throw CancellationError()
      }

      func image(for url: URL, maximumPixelSize: Int) async throws -> UIImage {
        try await image(for: url)
      }
    }

    @Test
    func resizingFocusedCardUpdatesScaleAndPreservesStyle() {
      let cell = FocusedCell(frame: CGRect(x: 0, y: 0, width: 400, height: 240))
      let configuration = MoreAppsConfiguration(
        cardSpacing: 32, contentInsets: .init(top: 8, leading: 16, bottom: 8, trailing: 16)
      )
      cell.configure(
        with: TestFixtures.app(platforms: [.tvOS]), configuration: configuration,
        imageLoader: UnusedLoader()
      )
      cell.layoutIfNeeded()
      #expect(cell.contentView.layer.borderWidth > 0)
      #expect(cell.layer.shadowOpacity > 0)
      // Distinct values catch layout reapplying the same focus defaults.
      cell.contentView.layer.borderWidth = 3
      cell.layer.shadowOpacity = 0.25
      cell.contentView.backgroundColor = .systemOrange

      let reduced = UIAccessibility.isReduceMotionEnabled
      let initialScale = cell.transform.a
      for width: CGFloat in [600, 400] {
        cell.bounds.size.width = width
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        let expected = MoreAppsCardMetrics.focusScale(
          width: width, spacing: configuration.cardSpacing, edgeInset: 16, reduceMotion: reduced
        )
        #expect(cell.transform == CGAffineTransform(scaleX: expected, y: expected))
        if reduced {
          #expect(cell.transform == .identity)
        } else if width == 600 {
          #expect(cell.transform.a < initialScale)
        } else {
          #expect(cell.transform.a == initialScale)
        }
        #expect(cell.contentView.layer.borderWidth == 3)
        #expect(cell.layer.shadowOpacity == 0.25)
        #expect(cell.contentView.backgroundColor == .systemOrange)
      }
    }
  }
#endif
