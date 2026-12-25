//
//  MoreAppsLocalizedTextTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/25/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation
import Testing

@testable import MoreAppsKitCore
@testable import MoreAppsNetworking

@Suite
struct MoreAppsLocalizedTextTests {
  // Japanese and Chinese are languages that the package's own strings lack.
  @Test(arguments: [
    (["ja"], "宇宙"),
    (["ko-KR"], "우주"),
    (["zh-Hant"], "太空"),
    (["zh-HK"], "太空"),
    (["zh-Hans", "ja"], "宇宙"),
    (["fr"], "Space"),
    ([], "Space"),
  ])
  func preferredLanguageComesFirstThenEnglish(preferences: [String], expected: String) {
    // German sorts before English, so falling back to the first tag instead of English is caught.
    let translations = ["de": "Weltraum", "en": "Space", "ko": "우주", "ja": "宇宙", "zh-Hant": "太空"]

    #expect(MoreAppsLocalizedText.text(in: translations, preferences: preferences) == expected)
  }

  @Test(arguments: [["en"], ["fr"]])
  func regionalEnglishCountsAsEnglish(preferences: [String]) {
    let translations = ["de": "Weltraum", "en-US": "Space"]

    #expect(MoreAppsLocalizedText.text(in: translations, preferences: preferences) == "Space")
  }

  @Test
  func blankTranslationsAreSkipped() {
    #expect(MoreAppsLocalizedText.text(in: ["ja": " \n", "en": "Space"], preferences: ["ja"]) == "Space")
    #expect(MoreAppsLocalizedText.text(in: ["ja": "", "ko": "우주"], preferences: ["ja"]) == "우주")
    #expect(MoreAppsLocalizedText.text(in: ["en": " "], preferences: ["en"]) == nil)
    #expect(MoreAppsLocalizedText.text(in: [:], preferences: ["en"]) == nil)
  }

  @Test
  func appTextFollowsTheHostAppLanguage() throws {
    let language = try #require(Bundle.main.preferredLocalizations.first)
    let app = try app(
      name: #"{"\#(language)":"Name","xx":"Other"}"#,
      subtitle: #"{"\#(language)":"Copy","xx":"Other"}"#)

    #expect(app.name == "Name")
    #expect(app.subtitle == "Copy")
  }

  @Test
  func catalogKeepsPlainTextAndEveryTranslationWhenEncodedAgain() throws {
    let apps = """
      [{"id":"space","bundleIdentifier":"com.example.space","destinations":[],"sortOrder":1,
        "name":{"en":"Space","ko":"우주"},"subtitle":{"en":"Stars","ja":"星"}},
       {"id":"plain","bundleIdentifier":"com.example.plain","destinations":[],"sortOrder":2,"name":"Plain"}]
      """
    let document = Data(#"{"version":1,"categories":[],"apps":\#(apps)}"#.utf8)

    let catalog = try JSONDecoder().decode(MoreAppsCatalog.self, from: document)
    let encoded = try JSONEncoder().encode(catalog.apps)

    #expect(catalog.apps.last?.name == "Plain")
    #expect(catalog.apps.last?.subtitle == nil)
    #expect(try json(encoded) == json(Data(apps.utf8)))
    #expect(try JSONDecoder().decode([MoreApp].self, from: encoded) == catalog.apps)
  }

  @Test
  func appWithoutUsableTranslationsShowsItsID() throws {
    let app = try app(name: #"{"en":" "}"#, subtitle: "{}")

    #expect(app.name == "sample")
    #expect(app.subtitle == nil)
  }

  @Test(arguments: ["1", "null", #"["Space"]"#, #"{"en":1}"#])
  func nameOfAnotherTypeFailsDecoding(name: String) {
    #expect(throws: DecodingError.self) {
      try app(name: name, subtitle: "null")
    }
  }

  @Test(arguments: ["1", #"["Space"]"#])
  func typeErrorNamesBothAcceptedForms(name: String) throws {
    let context = try typeMismatch(name: name)

    #expect(context.codingPath.map(\.stringValue) == ["name"])
    #expect(context.debugDescription == "Expected a string or translations keyed by language tag.")
  }

  @Test
  func typeErrorOfATranslationNamesItsLanguageTag() throws {
    let context = try typeMismatch(name: #"{"en":"Space","ko":1}"#)

    #expect(context.codingPath.map(\.stringValue) == ["name", "ko"])
  }

  private func typeMismatch(name: String) throws -> DecodingError.Context {
    let error = try #require(throws: DecodingError.self) {
      try app(name: name, subtitle: "null")
    }
    guard case .typeMismatch(_, let context) = error else { throw error }
    return context
  }

  private func app(name: String, subtitle: String) throws -> MoreApp {
    let json = """
      {"id":"sample","bundleIdentifier":"com.example.sample","destinations":[],"sortOrder":0,
       "name":\(name),"subtitle":\(subtitle)}
      """
    return try JSONDecoder().decode(MoreApp.self, from: Data(json.utf8))
  }

  private func json(_ data: Data) throws -> NSArray {
    try #require(JSONSerialization.jsonObject(with: data) as? NSArray)
  }
}
