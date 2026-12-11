//
//  MoreAppsCardMetrics.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/12/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

@MainActor
struct MoreAppsCardMetrics {
  let stacked: Bool
  let nameLines: Int
  let subtitleLines: Int
  let size: CGSize
  #if os(tvOS)
    static let iconSize: CGFloat = 96
    static let focusPadding: CGFloat = 20
    static let width: CGFloat = 600

    static func focusScale(spacing: CGFloat, reduceMotion: Bool) -> CGFloat {
      // Reserve room for both neighbors during coordinated focus changes.
      reduceMotion ? 1 : 1 + min(0.05, max(0, spacing - 2) / width)
    }
  #else
    static let iconSize: CGFloat = 56
    static let focusPadding: CGFloat = 0
  #endif

  init(traits: UITraitCollection, availableWidth: CGFloat, showsSubtitle: Bool) {
    #if os(tvOS)
      stacked = false
      let width = Self.width
    #else
      let accessibility = traits.preferredContentSizeCategory.isAccessibilityCategory
      let limit: CGFloat = accessibility ? 480 : (traits.horizontalSizeClass == .regular ? 380 : 340)
      let width = min(limit, max(1, availableWidth))
      stacked = accessibility || width < 220
    #endif
    nameLines = stacked ? 4 : 2
    subtitleLines = stacked ? 3 : 2

    func height(_ style: UIFont.TextStyle) -> CGFloat {
      ceil(UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight)
    }

    let subtitle = showsSubtitle ? CGFloat(subtitleLines) * height(.subheadline) + 3 : 0
    let text = CGFloat(nameLines) * height(.headline) + subtitle + 6 + height(.footnote)
    #if os(tvOS)
      let content = max(Self.iconSize, text)
    #else
      let content = stacked ? Self.iconSize + 12 + text : max(Self.iconSize, text)
    #endif
    size = CGSize(width: width, height: content + 28)
  }
}
