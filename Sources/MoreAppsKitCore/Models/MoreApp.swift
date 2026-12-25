//
//  MoreApp.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 8/1/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation

/// Metadata describing an app that can be promoted by the package's banner and full-screen views.
public struct MoreApp: Identifiable, Codable, Hashable, Sendable {
  /// A stable identifier used for diffing, events, and duplicate removal.
  public let id: String

  /// The target app's bundle identifier.
  public let bundleIdentifier: String

  /// The target app's display name in the host app's language.
  ///
  /// A JSON catalog can give the name as translations keyed by language tag. Without one for the host
  /// app's language this is the English name, then any other translation, and ``id`` if all are blank.
  public var name: String { localizedName.text ?? id }

  /// Optional supporting copy shown beneath the app name, in the host app's language.
  ///
  /// Translations are chosen as for ``name``. This is `nil` if all are blank.
  public var subtitle: String? { localizedSubtitle?.text }

  /// An optional remote icon URL.
  public let iconURL: URL?

  /// Platform-specific App Store and deep-link destinations.
  public let destinations: [MoreAppDestination]

  /// The ascending display priority.
  public let sortOrder: Int

  /// Optional grouping information for the full-screen catalog.
  public package(set) var category: MoreAppsCategory?

  private let localizedName: MoreAppsLocalizedText
  private let localizedSubtitle: MoreAppsLocalizedText?

  private enum CodingKeys: String, CodingKey {
    case id, bundleIdentifier, iconURL, destinations, sortOrder, category
    case localizedName = "name"
    case localizedSubtitle = "subtitle"
  }

  /// Creates app promotion metadata.
  ///
  /// - Parameters:
  ///   - id: A stable identifier for diffing and events.
  ///   - bundleIdentifier: The target app's bundle identifier.
  ///   - name: The target app's display name, already in the host app's language.
  ///   - subtitle: Optional supporting copy, already in the host app's language.
  ///   - iconURL: An optional remote icon URL.
  ///   - destinations: Platform-specific destinations.
  ///   - sortOrder: The ascending display priority.
  public init(
    id: String,
    bundleIdentifier: String,
    name: String,
    subtitle: String? = nil,
    iconURL: URL? = nil,
    destinations: [MoreAppDestination],
    sortOrder: Int
  ) {
    self.id = id
    self.bundleIdentifier = bundleIdentifier
    localizedName = .verbatim(name)
    localizedSubtitle = subtitle.map(MoreAppsLocalizedText.verbatim)
    self.iconURL = iconURL
    self.destinations = destinations
    self.sortOrder = sortOrder
  }

  /// Returns this app's destination for a platform, if one exists.
  ///
  /// - Parameter platform: The platform whose destination is needed.
  /// - Returns: The first matching destination, or `nil`.
  public func destination(
    for platform: MoreAppsPlatform
  ) -> MoreAppDestination? {
    destinations.first { $0.platform == platform }
  }

  /// Returns custom focus artwork, falling back to the package's first-screenshot catalog.
  ///
  /// - Parameter platform: The destination platform whose artwork is needed.
  /// - Returns: The destination's explicit URL first, then registered default artwork.
  ///   Returns `nil` if no matching destination or catalog artwork exists.
  ///   Omitting a custom URL opts into registered defaults; there is no per-app disable flag.
  public func resolvedBackgroundImageURL(for platform: MoreAppsPlatform) -> URL? {
    guard let destination = destination(for: platform) else { return nil }
    return destination.backgroundImageURL
      ?? MoreAppsDefaultBackgroundCatalog.imageURL(
        bundleIdentifier: bundleIdentifier, platform: platform)
  }
}
