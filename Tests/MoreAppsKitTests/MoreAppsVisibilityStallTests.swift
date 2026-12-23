//
//  MoreAppsVisibilityStallTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/23/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import MoreAppsKit
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  @MainActor
  @Suite(.serialized)
  struct MoreAppsVisibilityStallTests {
    private func makeHost() -> (window: UIWindow, host: UIView) {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
      let host = UIView(frame: window.bounds)
      window.addSubview(host)
      window.isHidden = false
      return (window, host)
    }

    /// Transparent for the first half of every cycle.
    private func lateFade(cycle: CFTimeInterval) -> CAKeyframeAnimation {
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 0, 1]
      fade.keyTimes = [0, 0.5, 1]
      fade.duration = cycle
      fade.repeatCount = .infinity
      return fade
    }

    // The owner checks on a later turn than the wake-up. Delaying that check
    // leaves a whole cycle unsampled without holding the main actor.
    @Test
    func lateCheckDoesNotSkipTheVisiblePhaseOfALoop() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let card = UIView(frame: host.bounds)
      host.addSubview(card)
      let visibility = MoreAppsVisibility()
      let cycle: CFTimeInterval = 0.6
      var seen = false
      var delayed = false
      var ended = false
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        let delay = delayed ? 0 : cycle + 0.05
        delayed = true
        Task { @MainActor in
          try? await Task.sleep(for: .seconds(delay))
          guard let visibility, let card else { return }
          if visibility.isVisible(card) { seen = true }
          // A check that asks for no further recheck is the last one.
          ended = !visibility.hasPendingRecheck
        }
      }
      card.layer.add(lateFade(cycle: cycle), forKey: "entrance")
      CATransaction.flush()
      #expect(!visibility.isVisible(card))
      let deadline = CACurrentMediaTime() + 30
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    @Test
    func stalledMainActorStillDeliversTheImpressionOfALoopingCell() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let row = MoreAppsView(configuration: .init(showsTitle: false))
      row.frame = host.bounds
      host.isHidden = true
      host.addSubview(row)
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
      await row.waitForPendingImpressions()
      let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
      let cell = try #require(list.cellForItem(at: IndexPath(item: 0, section: 0)))
      let fade = lateFade(cycle: 0.3)
      fade.beginTime = cell.layer.convertTime(CACurrentMediaTime(), from: nil)
      cell.layer.add(fade, forKey: "entrance")
      host.isHidden = false
      CATransaction.flush()
      // Let the tracker start its one cycle, then hold the main actor past it.
      try await Task.sleep(for: .milliseconds(60))
      let stallEnd = CACurrentMediaTime() + fade.duration + 0.05
      while CACurrentMediaTime() < stallEnd {}
      await delivered.wait()
      #expect(events == [.impression(appID: "sample")])
    }

    // A clock that jumps before every check makes every sample late without
    // holding the main actor, for far longer than the recovery budget.
    @Test
    func persistentStallsStopRestartingACoveredLoop() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let cover = UIView(frame: host.bounds)
      let card = UIView(frame: host.bounds)
      cover.alpha = 0
      host.addSubview(cover)
      cover.addSubview(card)
      var skew: CFTimeInterval = 0
      let visibility = MoreAppsVisibility(stallRecoveryLimit: 0.3) { CACurrentMediaTime() + skew }
      var ended = false
      var checks = 0
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        skew += 0.1
        Task { @MainActor in
          guard let visibility, let card else { return }
          checks += 1
          _ = visibility.isVisible(card)
          ended = !visibility.hasPendingRecheck
        }
      }
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.fromValue = 0
      pulse.toValue = 1
      pulse.duration = 0.2
      pulse.repeatCount = .infinity
      card.layer.add(pulse, forKey: "pulse")
      CATransaction.flush()
      #expect(!visibility.isVisible(card))
      // Without the bound, every late sample restarts the cycle and checks never stop.
      let deadline = CACurrentMediaTime() + 30
      while !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(ended, "checks: \(checks)")
    }
  }
#endif
