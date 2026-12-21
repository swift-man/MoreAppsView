//
//  MoreAppsAnimationSamplingTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/15/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  @MainActor
  struct MoreAppsAnimationSamplingTests {
    enum FiniteEffect: CaseIterable, Sendable {
      case count, duration, delayed
    }

    @Test(arguments: FiniteEffect.allCases, [0, 1, 2])
    func finiteEffectsStopAtTheirOriginalDeadline(effect: FiniteEffect, loopCount: Int) {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      let move = CABasicAnimation(keyPath: "position.x")
      move.duration = 1
      move.beginTime = 100
      switch effect {
      case .count: move.repeatCount = 600
      case .duration: move.repeatDuration = 600
      case .delayed: move.beginTime = 700
      }
      let loops = (0..<loopCount).map { index in
        let loop = CABasicAnimation(keyPath: "opacity")
        loop.duration = index == 0 ? 1 : 1.5
        loop.repeatCount = .infinity
        return loop
      }
      for now in [100.0, 102, 159.9, 160, 161] {
        sampler.prepare(for: "app")
        let active = sampler.needsRecheck(move, on: layer, key: "move", now: now)
        #expect(active == (now < 160))
        #expect(sampler.hasMovingGeometry)
        for (index, loop) in loops.enumerated() {
          let sampling = sampler.needsRecheck(loop, on: layer, key: "loop-\(index)", now: now)
          #expect(sampling == (now < 100 + loop.duration))
        }
        // Timing out the finite effect must not restart an expired joint cycle.
        #expect(sampler.finishPass(now: now) == (now < 160))
      }
      let replacement = CABasicAnimation(keyPath: "position.x")
      replacement.duration = 1
      sampler.prepare(for: "app")
      #expect(sampler.needsRecheck(replacement, on: layer, key: "move", now: 162))
    }

    @Test(arguments: [120.0, 0.5])
    func reverseLoopStopsAtCycleOrStart(position: Double) {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.beginTime = 100
      pulse.duration = 1
      pulse.speed = -1
      pulse.timeOffset = position
      pulse.repeatCount = .infinity
      let end = 100 + min(position, 1)
      #expect(sampler.needsRecheck(pulse, on: layer, now: 100))
      #expect(sampler.needsRecheck(pulse, on: layer, now: end - 0.1))
      #expect(!sampler.needsRecheck(pulse, on: layer, now: end))
    }

    @Test(arguments: [true, false])
    func loopBudgetsIncludeOnlyForwardDelay(reverse: Bool) {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.duration = 1
      pulse.repeatCount = .infinity
      pulse.beginTime = reverse ? 100 : 700
      pulse.speed = reverse ? -1 : 1
      pulse.timeOffset = reverse ? 120 : 0
      func check(_ now: Double) -> Bool {
        sampler.prepare(for: "app")
        let first = sampler.needsRecheck(pulse, on: layer, key: "a", now: now)
        let second = sampler.needsRecheck(pulse, on: layer, key: "b", now: now)
        return sampler.finishPass(now: now) || first || second
      }
      let end = reverse ? 105.0 : 160.0
      #expect(check(100))
      #expect(check(end - 0.1))
      #expect(!check(end))
    }

    @Test
    func pendingStartUsesOneStableLocalOrigin() {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.duration = 1
      #expect(sampler.needsRecheck(fade, on: layer, now: 100))
      #expect(!sampler.needsRecheck(fade, on: layer, now: 101))
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.duration = 1
      pulse.repeatCount = .infinity
      #expect(sampler.needsRecheck(pulse, on: layer, now: 100))
      pulse.beginTime = 100.1
      #expect(sampler.needsRecheck(pulse, on: layer, now: 101))
      #expect(!sampler.needsRecheck(pulse, on: layer, now: 101.2))
    }

    @Test
    func replacingLoopRestartsExpiredOverlapWindow() {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      func pulse() -> CAAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.duration = 1
        animation.repeatCount = .infinity
        return animation
      }
      let first = pulse()
      var second = pulse()
      func overlap(_ now: Double) -> Bool {
        sampler.prepare(for: "app")
        _ = sampler.needsRecheck(first, on: layer, key: "first", now: now)
        _ = sampler.needsRecheck(second, on: layer, key: "second", now: now)
        return sampler.finishPass(now: now)
      }
      #expect(overlap(100))
      #expect(!overlap(105.1))
      second = pulse()
      #expect(overlap(106))
      #expect(overlap(108))
      #expect(!overlap(111.1))
    }

    @Test
    func removingLoopReopensOneCycleWithoutAnotherRefresh() {
      let sampler = MoreAppsAnimationSampling()
      let layer = CALayer()
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.duration = 1
      pulse.repeatCount = .infinity
      func check(_ now: Double, both: Bool) -> Bool {
        sampler.prepare(for: "app")
        let first = sampler.needsRecheck(pulse, on: layer, key: "first", now: now)
        if both { _ = sampler.needsRecheck(pulse, on: layer, key: "second", now: now) }
        return sampler.finishPass(now: now) || first
      }
      #expect(check(100, both: true))
      #expect(!check(105.1, both: true))
      #expect(check(106, both: false))
      #expect(check(106.9, both: false))
      #expect(!check(107, both: false))
    }

    @Test
    func loopUsesDurationAssignedByLayer() throws {
      let layer = CALayer()
      let pulse = CABasicAnimation(keyPath: "opacity")
      pulse.fromValue = 0
      pulse.toValue = 1
      pulse.repeatCount = .infinity
      CATransaction.begin()
      defer { CATransaction.commit() }
      CATransaction.setAnimationDuration(0.75)
      layer.add(pulse, forKey: "pulse")
      let registered = try #require(layer.animation(forKey: "pulse"))
      #expect(registered.duration == 0.75)
      let sampler = MoreAppsAnimationSampling()
      #expect(sampler.needsRecheck(registered, on: layer, now: 100))
      #expect(!sampler.needsRecheck(registered, on: layer, now: 100.75))
    }
  }
#endif
