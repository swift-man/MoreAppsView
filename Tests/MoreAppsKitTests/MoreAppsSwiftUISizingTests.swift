//
//  MoreAppsSwiftUISizingTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct MoreAppsSwiftUISizingTests {
  @Test
  func filteredCatalogCollapsesAndRestoresAtSameWidth() {
    let other: MoreAppsPlatform = .current == .iOS ? .tvOS : .iOS
    let filtered = [TestFixtures.app(platforms: [other])]
    let visible = [TestFixtures.app(platforms: [.current])]
    let host = UIHostingController(rootView: MoreAppsSwiftUIView(apps: filtered))
    host.safeAreaRegions = []
    let proposal = CGSize(width: 500, height: 1000)
    #expect(host.sizeThatFits(in: proposal).height == 0)
    host.rootView = MoreAppsSwiftUIView(apps: visible)
    #expect(host.sizeThatFits(in: proposal).height > 0)
    host.rootView = MoreAppsSwiftUIView(apps: [])
    #expect(host.sizeThatFits(in: proposal).height == 0)
    host.rootView = MoreAppsSwiftUIView(apps: [], configuration: .init(hidesWhenEmpty: false))
    #expect(host.sizeThatFits(in: proposal).height > 0)
  }
}
