//
//  MoreAppCardFocusLayoutTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/17/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  #if os(tvOS)
    import Testing
    import UIKit

    @testable import MoreAppsKitCore

    // The motion notification reaches every live cell, including the resize fixture.
    @Suite(.serialized)
    @MainActor
    struct MoreAppCardFocusLayoutTests {
      // Keep the real configuration and layout paths independent of simulator settings.
      private final class FocusedCell: MoreAppCardCell {
        override var isFocused: Bool { true }
        var reduced = false
        override var reduceMotionEnabled: Bool { reduced }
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

      @Test(arguments: [UIUserInterfaceStyle.light, .dark])
      func motionNotificationsUpdateOnlyTheFocusedCardWithoutRelayout(style: UIUserInterfaceStyle) throws {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 240)
        // Detached views can report an unspecified style in a scene-less test host.
        let window = UIWindow(frame: frame)
        window.overrideUserInterfaceStyle = style
        defer { window.subviews.forEach { $0.removeFromSuperview() } }
        let focused = FocusedCell(frame: frame)
        let unfocused = MoreAppCardCell(frame: frame)
        for cell in [focused, unfocused] {
          window.addSubview(cell)
          cell.configure(
            with: TestFixtures.app(platforms: [.tvOS]), configuration: .default,
            imageLoader: UnusedLoader()
          )
          cell.layoutIfNeeded()
        }

        // Compare SDR backgrounds at 8-bit sRGB precision, ignoring conversion noise.
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        func background(of cell: MoreAppCardCell) throws -> [Int] {
          let traits = cell.contentView.traitCollection
          try #require(traits.userInterfaceStyle == style)
          let color = try #require(cell.contentView.backgroundColor)
          let resolved = color.resolvedColor(with: traits).cgColor
          let rgb = try #require(resolved.converted(to: space, intent: .defaultIntent, options: nil))
          let components = try #require(rgb.components)
          return components.map { Int(($0 * 255).rounded()) }
        }

        let zoom = focused.transform
        let border = focused.contentView.layer.borderWidth
        let shadow = focused.layer.shadowOpacity
        let focusedBackground = try background(of: focused)
        let unfocusedBackground = try background(of: unfocused)
        #expect(zoom.a > 1)
        #expect(border > 0)
        #expect(shadow > 0)
        #expect(focusedBackground != unfocusedBackground)

        // Check synchronously: a layout pass could mask a missing observer.
        for reduced in [true, false] {
          focused.reduced = reduced
          NotificationCenter.default.post(name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
          #expect(focused.transform == (reduced ? .identity : zoom))
          #expect(focused.contentView.layer.borderWidth == border)
          #expect(focused.layer.shadowOpacity == shadow)
          #expect(try background(of: focused) == focusedBackground)
          #expect(unfocused.transform == .identity)
          #expect(unfocused.contentView.layer.borderWidth == 0)
          #expect(unfocused.layer.shadowOpacity == 0)
          #expect(try background(of: unfocused) == unfocusedBackground)
        }
      }

      @Test(arguments: [false, true])
      func resizingFocusedCardUpdatesScaleAndPreservesStyle(reduced: Bool) {
        let cell = FocusedCell(frame: CGRect(x: 0, y: 0, width: 400, height: 240))
        cell.reduced = reduced
        let configuration = MoreAppsConfiguration(
          cardSpacing: 32, contentInsets: .init(top: 8, leading: 24, bottom: 8, trailing: 16)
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

        let edgeInset = min(configuration.contentInsets.leading, configuration.contentInsets.trailing)
        let initialScale = cell.transform.a
        if reduced {
          #expect(cell.transform == .identity)
          // A stale zoom must be cleared even when the expected scale stays at one.
          cell.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        }
        for width: CGFloat in [600, 400] {
          cell.bounds.size.width = width
          cell.setNeedsLayout()
          cell.layoutIfNeeded()
          let expected = MoreAppsCardMetrics.focusScale(
            width: width, spacing: configuration.cardSpacing, edgeInset: edgeInset, reduceMotion: reduced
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
#endif
