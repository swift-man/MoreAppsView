//
//  MoreAppsCategory.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation

/// Resolved catalog metadata preserved when encoding an individual app.
public struct MoreAppsCategory: Codable, Hashable, Sendable {
  /// Stable category identifier.
  public let id: String
  /// Display names keyed by language tag.
  public let title: [String: String]
  /// Ascending section priority.
  public let sortOrder: Int

  func label(preferences: [String]) -> String {
    let labels = title.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    for language in preferences {
      if let exact = labels[language] { return exact }
      if let base = Locale(identifier: language).language.languageCode?.identifier,
        let value = labels[base]
      {
        return value
      }
    }
    return labels["en"] ?? labels.keys.sorted().first.flatMap { labels[$0] } ?? id
  }
}

struct MoreAppsSection {
  let title: String?
  let apps: [MoreApp]

  // Input has already passed the reducer's eligibility, ordering and deduplication rules.
  // The host app can be localized for languages that this package's own strings lack.
  static func grouped(_ apps: [MoreApp], preferences: [String] = Bundle.main.preferredLocalizations) -> [Self] {
    let groups = Dictionary(grouping: apps, by: { $0.category?.id })
    // In array catalogs the first eligible app in display order defines the row metadata.
    let categories = groups.values.compactMap { $0.first?.category }.sorted {
      ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id)
    }
    var rows = categories.map {
      Self(title: $0.label(preferences: preferences), apps: groups[$0.id] ?? [])
    }
    if let others = groups[nil] {
      let title = rows.isEmpty ? nil : String(localized: "more_apps_other", bundle: .module)
      rows.append(Self(title: title, apps: others))
    }
    return rows
  }
}
