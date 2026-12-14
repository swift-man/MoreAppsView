//
//  MoreAppsViewportTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Testing
import UIKit

@testable import MoreAppsKitCore

extension MoreAppsView {
  var viewportSubviews: [UIView] {
    subviews.compactMap { $0 as? UIScrollView }.first?.subviews ?? []
  }
}

@MainActor
struct MoreAppsViewportTests {
  @Test(arguments: [true, false])
  func fixedHeightKeepsLargeCardsAboveSibling(showsTitle: Bool) async throws {
    let host = UIView(frame: CGRect(x: 0, y: 0, width: 500, height: 400))
    let sibling = UIView(frame: CGRect(x: 0, y: 80, width: 500, height: 320))
    let row = MoreAppsView(configuration: .init(title: "Apps", showsTitle: showsTitle))
    host.addSubview(sibling)
    host.addSubview(row)
    row.frame = CGRect(x: 0, y: 0, width: 500, height: 80)
    row.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
    let applied = AsyncTestSignal()
    row.snapshotDidApply = { applied.signal() }
    row.setApps([TestFixtures.app(platforms: [.current])])
    await applied.wait()
    row.layoutIfNeeded()
    let viewport = try #require(row.subviews.compactMap { $0 as? UIScrollView }.first)
    let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
    let card = try #require(list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
    #expect(viewport.clipsToBounds && viewport.isScrollEnabled)
    #expect(viewport.convert(viewport.bounds, to: host).maxY <= sibling.frame.minY)
    #expect(list.convert(card.frame, to: host).maxY > sibling.frame.minY)
    let end = viewport.contentSize.height - viewport.bounds.height
    try #require(end > 0)
    viewport.setContentOffset(CGPoint(x: 0, y: end), animated: false)
    #expect(list.convert(card.frame, to: host).maxY <= sibling.frame.minY)
    #expect(host.hitTest(CGPoint(x: 50, y: 90), with: nil) === sibling)
  }
}
