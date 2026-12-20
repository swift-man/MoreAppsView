//
//  MoreAppsCardMetrics.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import UIKit

  @MainActor
  struct MoreAppsCardMetrics {
    static let contentInset: CGFloat = 14
    static let iconSpacing: CGFloat = 12
    static let textSpacing: CGFloat = 3
    static let subtitleToActionSpacing: CGFloat = 6
    // In the stacked layout, the icon and text share the same column.
    static var minimumWidth: CGFloat { iconSize + 2 * contentInset }
    let stacked: Bool
    let nameLines: Int
    let subtitleLines: Int
    let size: CGSize
    #if os(tvOS)
      static let iconSize: CGFloat = 96
      static let shadowRadius: CGFloat = 8
      static let shadowOffset: CGFloat = 5
      private static let maximumGrowth: CGFloat = 0.05

      static func focusPadding(for height: CGFloat) -> CGFloat {
        ceil(height * maximumGrowth / 2 + (shadowRadius + shadowOffset) * (1 + maximumGrowth))
      }
      static let maximumWidth: CGFloat = 600

      static func focusScale(width: CGFloat, spacing: CGFloat, edgeInset: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion, width > 0 else { return 1 }
        // Centered scaling consumes half the extra width on each side.
        let shadowSpace = min(edgeInset / 2, shadowRadius * (1 + maximumGrowth))
        let growth = max(0, min(spacing - 2, 2 * (edgeInset - shadowSpace)))
        return 1 + min(maximumGrowth, growth / width)
      }
    #else
      static let iconSize: CGFloat = 56
      static func focusPadding(for height: CGFloat) -> CGFloat { 0 }
    #endif

    static func stacksContent(width: CGFloat, traits: UITraitCollection) -> Bool {
      #if os(tvOS)
        return width < 360
      #else
        return traits.preferredContentSizeCategory.isAccessibilityCategory || width < 220
      #endif
    }

    init(traits: UITraitCollection, availableWidth: CGFloat, showsSubtitle: Bool) {
      #if os(tvOS)
        let limit = Self.maximumWidth
      #else
        let accessibility = traits.preferredContentSizeCategory.isAccessibilityCategory
        let limit: CGFloat = accessibility ? 480 : (traits.horizontalSizeClass == .regular ? 380 : 340)
      #endif
      let width = min(limit, max(1, availableWidth))
      stacked = Self.stacksContent(width: width, traits: traits)
      nameLines = stacked ? 4 : 2
      subtitleLines = stacked ? 3 : 2

      func height(_ style: UIFont.TextStyle) -> CGFloat {
        ceil(UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight)
      }

      let subtitle = showsSubtitle ? CGFloat(subtitleLines) * height(.subheadline) + Self.subtitleToActionSpacing : 0
      let textWidth = max(1, width - 2 * Self.contentInset - (stacked ? 0 : Self.iconSize + Self.iconSpacing))
      let action = Self.actionHeight(width: textWidth, traits: traits)
      let text = CGFloat(nameLines) * height(.headline) + Self.textSpacing + subtitle + action
      let content = stacked ? Self.iconSize + Self.iconSpacing + text : max(Self.iconSize, text)
      size = CGSize(width: width, height: content + 2 * Self.contentInset)
    }

    // Share measurements across rows while bounding storage during width animations.
    // Captions use the package bundle's fixed launch language, not a per-row locale.
    private static var actionMeasurements: [(width: CGFloat, font: UIFont, height: CGFloat)] = []

    // All cards in a row share one height, even when their destinations differ.
    static func actionHeight(width: CGFloat, traits: UITraitCollection) -> CGFloat {
      let font = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
      if let cached = actionMeasurements.last(where: { $0.width == width && $0.font == font }) {
        return cached.height
      }
      let commonKeys: [String.LocalizationValue] = [
        "more_apps_open_action", "more_apps_store_action", "more_apps_unavailable",
      ]
      #if os(iOS)
        let keys = commonKeys + ["more_apps_open_or_view_action"]
      #else
        let keys = commonKeys
      #endif
      let label = UILabel()
      label.font = font
      label.numberOfLines = 0
      label.lineBreakMode = .byWordWrapping
      let constraint = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
      let measured = keys.reduce(ceil(font.lineHeight)) { height, key in
        label.text = String(localized: key, bundle: .module)
        return max(height, ceil(label.sizeThatFits(constraint).height))
      }
      if actionMeasurements.count == 8 { actionMeasurements.removeFirst() }
      actionMeasurements.append((width, font, measured))
      return measured
    }
  }
#endif
