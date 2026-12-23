//
//  MoreAppsVisibilityStallTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/23/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  @MainActor
  struct MoreAppsVisibilityStallTests {
    @Test
    func stalledMainActorDoesNotSkipTheVisiblePhaseOfALoop() async throws {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
      let host = UIView(frame: window.bounds)
      let card = UIView(frame: host.bounds)
      window.addSubview(host)
      host.addSubview(card)
      window.isHidden = false
      defer { window.isHidden = true }
      let visibility = MoreAppsVisibility()
      var seen = false
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        if let card, visibility?.isVisible(card) == true { seen = true }
      }
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 0, 1]
      fade.keyTimes = [0, 0.5, 1]
      fade.duration = 0.6
      fade.repeatCount = .infinity
      card.layer.add(fade, forKey: "entrance")
      CATransaction.flush()
      #expect(!visibility.isVisible(card))
      #expect(visibility.hasPendingRecheck)
      // Hold the main actor past the only cycle the loop would be sampled for.
      let stallEnd = CACurrentMediaTime() + fade.duration + 0.05
      while CACurrentMediaTime() < stallEnd {}
      let deadline = CACurrentMediaTime() + 30
      while !seen, visibility.hasPendingRecheck, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }
  }
#endif
