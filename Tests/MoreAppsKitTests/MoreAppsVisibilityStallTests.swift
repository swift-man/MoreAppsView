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

  // These tests reproduce a stalled main actor by checking late or by injecting
  // a clock. Holding the main actor for a whole cycle would stall other suites too.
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
    // An unrelated check can run after the recheck is due but before it wakes.
    @Test(arguments: [false, true])
    func lateCheckDoesNotSkipTheVisiblePhaseOfALoop(extraCheckBeforeWake: Bool) async throws {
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
      if extraCheckBeforeWake {
        // Hold the main actor past the due time so the recheck cannot wake first.
        let due = CACurrentMediaTime() + 0.03
        while CACurrentMediaTime() < due {}
        #expect(visibility.hasPendingRecheck)
        #expect(!visibility.isVisible(card))
      }
      let deadline = CACurrentMediaTime() + 30
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    // While its row is hidden the owner skips the check a wake-up asks for.
    // That old wake-up must not count as a stall once the row is shown again.
    @Test
    func skippedWakeUpDoesNotSpendTheRecoveryBudgetOfTheNextContext() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let card = UIView(frame: host.bounds)
      host.addSubview(card)
      let cycle: CFTimeInterval = 0.6
      // Shorter than the late check below, so a budget spent early has run out by then.
      let visibility = MoreAppsVisibility(stallRecoveryLimit: 0.3)
      var seen = false
      var ended = false
      var skipsChecks = true
      var skipped = false
      var delayed = false
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        guard !skipsChecks else {
          skipped = true
          return
        }
        let delay = delayed ? 0 : cycle + 0.05
        delayed = true
        Task { @MainActor in
          try? await Task.sleep(for: .seconds(delay))
          guard let visibility, let card else { return }
          if visibility.isVisible(card) { seen = true }
          ended = !visibility.hasPendingRecheck
        }
      }
      card.layer.add(lateFade(cycle: cycle), forKey: "entrance")
      CATransaction.flush()
      let added = CACurrentMediaTime()
      #expect(!visibility.isVisible(card))
      let deadline = CACurrentMediaTime() + 30
      // Show the row early in the second cycle, so that both this check and the
      // late one a cycle later fall in a transparent half.
      while !skipped || CACurrentMediaTime() < added + cycle + 0.02, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(5))
      }
      // Showing the row starts a new sampling context, then the owner checks again.
      skipsChecks = false
      visibility.resetSampling()
      if visibility.isVisible(card) { seen = true }
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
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
