//
//  MoreAppsConfiguration.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 8/1/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import SwiftUI
#else
  import UIKit
#endif

/// Visual and behavioral options for the package's banner and full-screen views.
public struct MoreAppsConfiguration: Equatable {
  #if os(macOS)
    /// Native SwiftUI content insets.
    public typealias Insets = EdgeInsets
  #else
    /// Native directional content insets.
    public typealias Insets = NSDirectionalEdgeInsets
  #endif

  /// An optional title override. `nil` uses the package-localized title.
  public var title: String?

  /// Whether the title is visible.
  public var showsTitle: Bool

  /// Whether a banner hides itself when no apps are displayable.
  ///
  /// The full screen ignores this value and shows its empty state instead.
  public var hidesWhenEmpty: Bool

  /// The corner radius applied to each app card.
  public var cardCornerRadius: CGFloat

  /// Horizontal spacing in points, defaulting to 12 on iOS and 32 on tvOS.
  /// On tvOS, spacing and the smaller horizontal inset limit focus scaling.
  public var cardSpacing: CGFloat

  /// Insets around the scrolling card content.
  public var contentInsets: Insets

  /// An optional maximum number of displayed apps.
  public var maximumNumberOfItems: Int?

  /// Whether app subtitles are visible.
  public var showsSubtitle: Bool

  /// Custom URL schemes that may be opened as deep links.
  ///
  /// HTTPS Universal Links are always eligible and plain HTTP is always
  /// denied. Other schemes are denied unless their name appears in this set.
  public var allowedCustomDeepLinkSchemes: Set<String> {
    didSet {
      allowedCustomDeepLinkSchemes = Self.normalizedCustomSchemes(
        allowedCustomDeepLinkSchemes
      )
    }
  }

  /// The SF Symbol shown during loading or when no initial is available.
  public var placeholderSystemImageName: String

  /// The action performed after someone selects an app card.
  public var selectionBehavior: MoreAppsSelectionBehavior

  /// Creates a More Apps presentation configuration.
  ///
  /// - Parameters:
  ///   - title: An optional title override. `nil` uses package localization.
  ///   - showsTitle: Whether the title is visible.
  ///   - hidesWhenEmpty: Whether a banner hides when the filtered list is empty.
  ///     The full screen shows its empty state instead.
  ///   - cardCornerRadius: The card corner radius.
  ///   - cardSpacing: Horizontal gap in points (iOS: 12, tvOS: 32). On tvOS
  ///     this gap and the smaller horizontal inset limit focus scaling.
  ///   - contentInsets: Insets around the horizontal list.
  ///   - maximumNumberOfItems: An optional result limit.
  ///   - showsSubtitle: Whether subtitles are visible.
  ///   - allowedCustomDeepLinkSchemes: Custom, non-HTTP schemes explicitly
  ///     trusted by the host app. Scheme matching is case-insensitive.
  ///   - placeholderSystemImageName: The fallback SF Symbol name.
  ///   - selectionBehavior: The action performed after card selection.
  public init(
    title: String? = nil,
    showsTitle: Bool = true,
    hidesWhenEmpty: Bool = true,
    cardCornerRadius: CGFloat = 16,
    cardSpacing: CGFloat = MoreAppsPlatform.current == .tvOS ? 32 : 12,
    contentInsets: Insets = .init(
      top: 8,
      leading: 16,
      bottom: 8,
      trailing: 16
    ),
    maximumNumberOfItems: Int? = nil,
    showsSubtitle: Bool = true,
    allowedCustomDeepLinkSchemes: Set<String> = [],
    placeholderSystemImageName: String = "app.dashed",
    selectionBehavior: MoreAppsSelectionBehavior = .directOpen
  ) {
    self.title = title
    self.showsTitle = showsTitle
    self.hidesWhenEmpty = hidesWhenEmpty
    self.cardCornerRadius = cardCornerRadius
    self.cardSpacing = cardSpacing
    self.contentInsets = contentInsets
    self.maximumNumberOfItems = maximumNumberOfItems
    self.showsSubtitle = showsSubtitle
    self.allowedCustomDeepLinkSchemes = Self.normalizedCustomSchemes(
      allowedCustomDeepLinkSchemes
    )
    self.placeholderSystemImageName = placeholderSystemImageName
    self.selectionBehavior = selectionBehavior
  }

  /// The default App Store-style card configuration.
  public static let `default` = MoreAppsConfiguration()

  private static func normalizedCustomSchemes(
    _ schemes: Set<String>
  ) -> Set<String> {
    Set(schemes.lazy.map { $0.lowercased() }.filter { !$0.isEmpty })
  }
}
