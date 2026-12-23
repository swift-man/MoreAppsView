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

    /// Ends a run that scheduling kept from reaching the case under test.
    /// It is always logged, because the summary of a parameterized test does not
    /// show a cancelled case. Swift 6.3 also records the cancellation.
    private func notJudged(_ reason: String) throws {
      print("MoreAppsVisibilityStallTests: \(reason), not judged")
      #if compiler(>=6.3)
        try Test.cancel("\(reason), not judged")
      #endif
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
      // A starved run can already see the card here. That is no failure of the fix.
      if visibility.isVisible(card) { seen = true }
      if extraCheckBeforeWake {
        // Hold the main actor past the due time so the recheck cannot wake first.
        let due = CACurrentMediaTime() + 0.03
        while CACurrentMediaTime() < due {}
        if visibility.isVisible(card) { seen = true }
      }
      let deadline = CACurrentMediaTime() + 30
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    // One wake-up checks every card. A delay between two of them leaves the
    // later card unsampled for a cycle just like a late wake-up does.
    @Test
    func delayBetweenTwoCardsOfOneCheckDoesNotSkipTheLaterCard() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let steady = UIView(frame: host.bounds)
      let card = UIView(frame: host.bounds)
      host.addSubview(steady)
      host.addSubview(card)
      let visibility = MoreAppsVisibility()
      let cycle: CFTimeInterval = 0.6
      var seen = false
      var delayed = false
      var ended = false
      visibility.observeHosts(of: host) { [weak visibility, weak steady, weak card] in
        let delay = delayed ? 0 : cycle + 0.05
        delayed = true
        Task { @MainActor in
          guard let visibility, let steady, let card else { return }
          // The first card is checked on time and needs no further recheck.
          _ = visibility.isVisible(steady)
          try? await Task.sleep(for: .seconds(delay))
          if visibility.isVisible(card) { seen = true }
          ended = !visibility.hasPendingRecheck
          // The owner ends every check like this.
          visibility.forgetWokenRecheck()
        }
      }
      card.layer.add(lateFade(cycle: cycle), forKey: "entrance")
      CATransaction.flush()
      if visibility.isVisible(card) { seen = true }
      let deadline = CACurrentMediaTime() + 30
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    // While its row is hidden the owner skips the check a wake-up asks for.
    // That old wake-up must not count as a stall once the row is shown again.
    // The owner either gets a new sampling context or just resumes checking.
    @Test(arguments: [true, false])
    func skippedWakeUpDoesNotSpendTheRecoveryBudget(newContext: Bool) async throws {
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
          if !newContext { visibility?.forgetWokenRecheck() }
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
      if visibility.isVisible(card) { seen = true }
      let deadline = CACurrentMediaTime() + 30
      // Resume in a transparent half, so that the late check a cycle later falls
      // in one too. Without a new context the one sampled cycle must still be
      // running, and the skipped wake-up must already look late.
      let resume = added + (newContext ? cycle + 0.02 : 0.1)
      while !seen, !skipped || CACurrentMediaTime() < resume, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(5))
      }
      // The owner checks again, with or without a new sampling context.
      skipsChecks = false
      if newContext { visibility.resetSampling() }
      // A starved run can resume after the one sampled cycle ended. Nothing is
      // left to recheck then, which says nothing about the skipped wake-up.
      let resumedLate = !newContext && CACurrentMediaTime() - added >= cycle
      if visibility.isVisible(card) { seen = true }
      if !seen, resumedLate {
        try notJudged("resumed after the sampled cycle ended")
        return
      }
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    // A recheck armed before a new sampling context wakes up inside it. A stall
    // that ended before the context began must not spend its recovery budget.
    @Test
    func recheckArmedBeforeANewContextDoesNotSpendItsRecoveryBudget() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let card = UIView(frame: host.bounds)
      host.addSubview(card)
      let cycle: CFTimeInterval = 0.6
      var skew: CFTimeInterval = 0
      // Shorter than the late check below, so a budget spent early has run out by then.
      let visibility = MoreAppsVisibility(stallRecoveryLimit: 0.3) { CACurrentMediaTime() + skew }
      var seen = false
      var ended = false
      var wakeUps = 0
      var contextStart = CACurrentMediaTime()
      var firstCheckWasLate = false
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        // Only the second check is a cycle late.
        let delay = wakeUps == 1 ? cycle + 0.05 : 0
        let isFirst = wakeUps == 0
        wakeUps += 1
        Task { @MainActor in
          try? await Task.sleep(for: .seconds(delay))
          guard let visibility, let card else { return }
          if isFirst { firstCheckWasLate = CACurrentMediaTime() - contextStart > 0.045 }
          if visibility.isVisible(card) { seen = true }
          ended = !visibility.hasPendingRecheck
        }
      }
      card.layer.add(lateFade(cycle: cycle), forKey: "entrance")
      CATransaction.flush()
      if visibility.isVisible(card) { seen = true }
      // The clock jumps as if the main actor had stalled, then the context changes
      // before the pending recheck wakes.
      skew = 1
      contextStart = CACurrentMediaTime()
      visibility.resetSampling()
      let deadline = CACurrentMediaTime() + 30
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      // A first check that really ran late is a stall of the new context, and
      // rightly spends its short budget.
      if !seen, firstCheckWasLate {
        try notJudged("the first check ran late")
        return
      }
      #expect(seen)
    }

    // The opposite direction of the bound: a new context recovers again.
    @Test
    func newContextRecoversAfterTheRecoveryBudgetRanOut() async throws {
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let card = UIView(frame: host.bounds)
      host.addSubview(card)
      let cycle: CFTimeInterval = 0.6
      var skew: CFTimeInterval = 0
      let visibility = MoreAppsVisibility(stallRecoveryLimit: 0.3) { CACurrentMediaTime() + skew }
      var seen = false
      var ended = false
      var wakeUps = 0
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        wakeUps += 1
        // The test body takes the first check. The second one is a cycle late.
        guard wakeUps > 1 else { return }
        let delay = wakeUps == 2 ? cycle + 0.05 : 0
        Task { @MainActor in
          try? await Task.sleep(for: .seconds(delay))
          guard let visibility, let card else { return }
          if visibility.isVisible(card) { seen = true }
          ended = !visibility.hasPendingRecheck
        }
      }
      card.layer.add(lateFade(cycle: cycle), forKey: "entrance")
      CATransaction.flush()
      if visibility.isVisible(card) { seen = true }
      let deadline = CACurrentMediaTime() + 30
      // A card that is already visible arms no recheck to wait for.
      while !seen, wakeUps == 0, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(5))
      }
      // A late sample starts the budget, and the clock then runs past it.
      skew = 1
      if visibility.isVisible(card) { seen = true }
      skew = 2
      visibility.resetSampling()
      if visibility.isVisible(card) { seen = true }
      while !seen, !ended, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(seen)
    }

    // The clock moves only when a recheck wakes, so every sample is late by exactly
    // this much however the run is scheduled. A wake-up below the threshold keeps
    // its samples and the one cycle ends; one above it restarts the cycle each time.
    @Test(arguments: [(-0.01, false), (0.01, true)])
    func onlyWakeUpsPastTheThresholdRestartSampling(offset: CFTimeInterval, restarts: Bool) async throws {
      let lateness = MoreAppsVisibility.stallThreshold + offset
      let (window, host) = makeHost()
      defer { window.isHidden = true }
      let cover = UIView(frame: host.bounds)
      let card = UIView(frame: host.bounds)
      cover.alpha = 0
      host.addSubview(cover)
      cover.addSubview(card)
      var clock: CFTimeInterval = 0
      // The budget never runs out here, so only the threshold decides.
      let visibility = MoreAppsVisibility(stallRecoveryLimit: 3600) { clock }
      defer { visibility.stopObserving() }
      var ended = false
      var checks = 0
      visibility.observeHosts(of: host) { [weak visibility, weak card] in
        clock += MoreAppsVisibility.recheckInterval + lateness
        Task { @MainActor in
          guard let visibility, let card else { return }
          checks += 1
          _ = visibility.isVisible(card)
          ended = !visibility.hasPendingRecheck
        }
      }
      let cycle: CFTimeInterval = 0.2
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.fromValue = 0
      pulse.toValue = 1
      pulse.duration = cycle
      pulse.repeatCount = .infinity
      card.layer.add(pulse, forKey: "pulse")
      CATransaction.flush()
      let started = CACurrentMediaTime()
      #expect(!visibility.isVisible(card))
      // Rechecks are at least 16 ms apart, so several cycles pass before the last one.
      let deadline = started + 30
      while !ended, CACurrentMediaTime() < started + cycle * 5 || checks < 20, CACurrentMediaTime() < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(ended != restarts, "checks: \(checks)")
      // A run that timed out before enough rechecks has not shown a restart.
      if restarts { #expect(checks >= 20) }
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
