//
//  MoreAppsLocalizedText.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/25/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation

/// Catalog text given either as one string for every language or as translations keyed by language tag.
///
/// Holds the translations rather than the chosen one, so encoding an app again keeps its other languages.
enum MoreAppsLocalizedText: Codable, Hashable, Sendable {
  case verbatim(String)
  case translations([String: String])

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let text = try? container.decode(String.self) {
      self = .verbatim(text)
      return
    }
    do {
      self = .translations(try container.decode([String: String].self))
    } catch DecodingError.typeMismatch(_, let context) where context.codingPath.count == decoder.codingPath.count,
      DecodingError.valueNotFound(_, let context) where context.codingPath.count == decoder.codingPath.count
    {
      // A wrong translation has a longer path and keeps its own error, which names the language tag.
      throw DecodingError.typeMismatch(
        Self.self,
        DecodingError.Context(
          codingPath: decoder.codingPath,
          debugDescription: "Expected a string or translations keyed by language tag."))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .verbatim(let text): try container.encode(text)
    case .translations(let translations): try container.encode(translations)
    }
  }

  /// The text to show in the host app, or `nil` when every translation is blank.
  var text: String? {
    switch self {
    case .verbatim(let text): text
    case .translations(let translations):
      Self.text(in: translations, preferences: Bundle.main.preferredLocalizations)
    }
  }

  /// Matches tags the way the system picks an app's localization: preferred languages, English, then any other tag.
  static func text(in translations: [String: String], preferences: [String]) -> String? {
    let texts = translations.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    let tags = Bundle.preferredLocalizations(from: texts.keys.sorted(), forPreferences: preferences + ["en"])
    return tags.first.flatMap { texts[$0] }
  }
}
