//
//  MoreAppsCatalog.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation
import MoreAppsKitCore

struct MoreAppsCatalog: Decodable {
  let apps: [MoreApp]

  private enum Keys: String, CodingKey { case version, categories, apps }
  private enum ItemKeys: String, CodingKey { case categoryID }

  init(from decoder: Decoder) throws {
    guard let document = try? decoder.container(keyedBy: Keys.self) else {
      apps = try [MoreApp](from: decoder)
      return
    }
    guard try document.decode(Int.self, forKey: .version) == 1 else {
      throw DecodingError.dataCorruptedError(forKey: .version, in: document, debugDescription: "Unsupported catalog")
    }
    let categories = try document.decode([MoreAppsCategory].self, forKey: .categories)
    var index: [String: MoreAppsCategory] = [:]
    for category in categories {
      guard !category.id.isEmpty, index.updateValue(category, forKey: category.id) == nil else {
        throw DecodingError.dataCorruptedError(
          forKey: .categories, in: document, debugDescription: "Invalid category ID")
      }
    }
    var items = try document.nestedUnkeyedContainer(forKey: .apps)
    var result: [MoreApp] = []
    while !items.isAtEnd {
      let item = try items.superDecoder()
      let fields = try item.container(keyedBy: ItemKeys.self)
      var app = try MoreApp(from: item)
      app.category = try fields.decodeIfPresent(String.self, forKey: .categoryID).flatMap { index[$0] }
      result.append(app)
    }
    apps = result
  }
}
