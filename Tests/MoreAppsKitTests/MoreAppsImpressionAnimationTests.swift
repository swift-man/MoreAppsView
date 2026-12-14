//
//  MoreAppsImpressionAnimationTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKit
import Testing
import UIKit

@testable import MoreAppsKitCore

@MainActor
struct MoreAppsImpressionAnimationTests {
  @Test(arguments: [true, false])
  func delayedHostRevealRecordsOnce(seekWhilePaused: Bool) async throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIView(frame: window.bounds)
    let row = MoreAppsView(configuration: .init(showsTitle: false))
    host.alpha = 0
    row.frame = host.bounds
    window.addSubview(host)
    host.addSubview(row)
    window.isHidden = false
    defer { window.isHidden = true }
    let applied = AsyncTestSignal()
    let delivered = AsyncTestSignal()
    var events: [MoreAppsEvent] = []
    row.snapshotDidApply = { applied.signal() }
    row.onEvent = {
      events.append($0)
      delivered.signal()
    }
    row.setApps([TestFixtures.app(platforms: [.current])])
    await applied.wait()
    row.layoutIfNeeded()
    let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
    let cell = try #require(list.cellForItem(at: IndexPath(item: 0, section: 0)))
    let start = host.layer.convertTime(CACurrentMediaTime(), from: nil)
    host.layer.speed = 0
    host.layer.timeOffset = start
    let reveal = CAKeyframeAnimation(keyPath: "opacity")
    reveal.values = [0, 0, 1, 1]
    reveal.keyTimes = [0, 0.55, 0.65, 1]
    reveal.beginTime = start
    reveal.duration = 1.1
    host.layer.add(reveal, forKey: "late")
    if !seekWhilePaused {
      let pulse = CAKeyframeAnimation(keyPath: "opacity")
      pulse.values = [0, 0, 1, 1, 0]
      pulse.beginTime = start
      pulse.duration = pulseDuration
      pulse.repeatCount = .infinity
      cell.layer.add(pulse, forKey: "pulse")
    }
    CATransaction.flush()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events.isEmpty)
    if seekWhilePaused {
      host.layer.timeOffset = start + 0.9
    } else {
      host.layer.speed = 1
      host.layer.timeOffset = 0
      host.layer.beginTime = host.layer.convertTime(CACurrentMediaTime(), from: nil) - start
    }
    await delivered.wait()
    #expect(host.layer.convertTime(CACurrentMediaTime(), from: nil) - start > pulseDuration)
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events == [.impression(appID: "sample")])
  }

  private let pulseDuration: CFTimeInterval = 0.5
}
