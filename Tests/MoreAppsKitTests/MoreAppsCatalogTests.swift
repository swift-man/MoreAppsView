//
//  MoreAppsCatalogTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation
import Testing

@testable import MoreAppsKitCore
@testable import MoreAppsNetworking

struct MoreAppsCatalogTests {
  @Test
  func sectionsFollowFilteringAndLocalizedOrder() throws {
    let apps = [
      TestFixtures.app(id: "first", sortOrder: 2),
      TestFixtures.app(id: "second", sortOrder: 1),
      TestFixtures.app(id: "unknown"),
      TestFixtures.app(id: "tv", platforms: [.tvOS]),
      TestFixtures.app(id: "other"),
      TestFixtures.app(id: "last"),
    ]
    let ids = ["space", "space", "missing", "tv", "games", "space"]
    let items = try zip(apps, ids).map { app, id -> [String: Any] in
      var item = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(app)) as? [String: Any])
      item["categoryID"] = id
      return item
    }
    let document: [String: Any] = [
      "version": 1, "apps": items,
      "categories": [
        ["id": "games", "title": ["en": "Games"], "sortOrder": 20],
        ["id": "space", "title": ["ko": "우주", "en": "Space"], "sortOrder": 10],
        ["id": "tv", "title": ["en": "TV"], "sortOrder": 0],
      ],
    ]
    let data = try JSONSerialization.data(withJSONObject: document)
    let catalog = try JSONDecoder().decode(MoreAppsCatalog.self, from: data)
    let encoded = try JSONEncoder().encode(catalog.apps)
    let decoded = try JSONDecoder().decode([MoreApp].self, from: encoded)
    #expect(decoded == catalog.apps)
    #expect(decoded.first?.category?.id == "space")
    let filtered = MoreAppsFilter.filtered(catalog.apps, for: .iOS, excluding: nil)
    let rows = MoreAppsSection.grouped(filtered, preferences: ["ko-KR"])
    #expect(rows.map { $0.apps.map(\.id) } == [["last", "second", "first"], ["other"], ["unknown"]])
    #expect(rows.first?.title == "우주")
    #expect(rows.dropFirst().first?.title == "Games")
    #expect(MoreAppsSection.grouped(apps).first?.title == nil)
    #expect(MoreAppsSection.grouped([]).isEmpty)
  }

  @Test
  func arrayGroupsConflictingMetadataByCategoryID() throws {
    var later = TestFixtures.app(id: "later", sortOrder: 2)
    later.category = MoreAppsCategory(id: "space", title: ["en": "Old"], sortOrder: 1)
    var first = TestFixtures.app(id: "first", sortOrder: 0)
    first.category = MoreAppsCategory(id: "space", title: ["en": "Space"], sortOrder: 3)
    var games = TestFixtures.app(id: "games", sortOrder: 1)
    games.category = MoreAppsCategory(id: "games", title: ["en": "Games"], sortOrder: 2)

    let data = try JSONEncoder().encode([later, first, games])
    let catalog = try JSONDecoder().decode(MoreAppsCatalog.self, from: data)
    let eligible = MoreAppsFilter.filtered(catalog.apps, for: .iOS, excluding: nil)
    let rows = MoreAppsSection.grouped(eligible, preferences: ["en"])
    #expect(rows.map(\.title) == ["Games", "Space"])
    #expect(rows.map { $0.apps.map(\.id) } == [["games"], ["first", "later"]])
  }

  @Test
  func invalidVersionOrDuplicateIDsFail() {
    for json in [
      #"{"version":2,"categories":[],"apps":[]}"#,
      """
      {"version":1,"apps":[],"categories":[
        {"id":"a","title":{"en":"A"},"sortOrder":1},
        {"id":"a","title":{"en":"B"},"sortOrder":2}]}
      """,
    ] {
      #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(MoreAppsCatalog.self, from: Data(json.utf8))
      }
    }
  }

  @Test
  func cacheIsBoundedIsolatedAndRejectsStaleWrites() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cache = MoreAppsCatalogCache(directory: directory)
    let url = try #require(URL(string: "https://example.com/a"))
    let old = await cache.begin(url)
    let latest = await cache.begin(url)
    let data = Data("[]".utf8)
    await cache.finish(url, revision: latest, data: data)
    await cache.finish(url, revision: old, data: Data("bad".utf8))
    #expect(await cache.read(url, limit: 2) == data)
    #expect(await cache.read(url, limit: 1) == nil)
    #expect(await cache.read(url.appending(path: "b"), limit: 5) == nil)

    let earlier = await cache.begin(url)
    let failed = await cache.begin(url)
    await cache.finish(url, revision: failed, data: nil)
    let replacement = Data("new".utf8)
    await cache.finish(url, revision: earlier, data: replacement)
    #expect(await cache.read(url, limit: 3) == replacement)
  }
}
