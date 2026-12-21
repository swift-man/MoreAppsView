//
//  MoreAppCardShadowTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/17/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  #if os(tvOS)
    import Testing
    import UIKit

    @testable import MoreAppsKitCore

    @MainActor
    struct MoreAppCardShadowTests {
      @Test
      func shadowTracksSizeAndRadiusIndependently() throws {
        let cell = MoreAppCardCell(frame: CGRect(x: 0, y: 0, width: 500, height: 200))
        func checkShadow() throws {
          cell.setNeedsLayout()
          cell.layoutIfNeeded()
          let path = try #require(cell.layer.shadowPath)
          let expected = UIBezierPath(roundedRect: cell.bounds, cornerRadius: cell.contentView.layer.cornerRadius)
          #expect(path == expected.cgPath)
        }
        cell.contentView.layer.cornerRadius = 12
        try checkShadow()
        cell.bounds.size.width = 600
        try checkShadow()
        cell.contentView.layer.cornerRadius = 24
        try checkShadow()
      }
    }
  #endif
#endif
