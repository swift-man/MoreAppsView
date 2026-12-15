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

  enum Reveal: CaseIterable, Sendable {
    case hidden, opacity, scroll
  }

  @Test(arguments: Reveal.allCases)
  func revealingHostRestartsExpiredCardPulse(reveal: Reveal) async throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIScrollView(frame: window.bounds)
    host.contentSize = CGSize(width: 500, height: 1200)
    let row = MoreAppsView(configuration: .init(showsTitle: false))
    row.frame = host.bounds
    switch reveal {
    case .hidden: host.isHidden = true
    case .opacity: host.alpha = 0
    case .scroll: row.frame.origin.y = 600
    }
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
    let pulse = CAKeyframeAnimation(keyPath: reveal == .scroll ? "position.x" : "opacity")
    if reveal == .scroll {
      let x = cell.layer.position.x
      pulse.values = [x + 1000, x + 1000, x, x, x + 1000]
    } else {
      pulse.values = [0, 0, 1, 1, 0]
    }
    pulse.keyTimes = [0, 0.5, 0.6, 0.85, 1]
    pulse.duration = pulseDuration
    pulse.repeatCount = .infinity
    let start = cell.layer.convertTime(CACurrentMediaTime(), from: nil)
    pulse.beginTime = start
    cell.layer.add(pulse, forKey: "pulse")
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    // Seek the cell, not the observed host, so the seek cannot trigger a retry.
    let concealedTime = start + pulseDuration * 2
    cell.layer.speed = 0
    cell.layer.timeOffset = concealedTime
    CATransaction.flush()
    #expect(events.isEmpty)
    let displayed = try #require(cell.layer.presentation())
    if reveal == .scroll {
      #expect(displayed.frame.minX > host.bounds.maxX)
    } else {
      #expect(displayed.opacity == 0)
    }
    cell.layer.speed = 1
    cell.layer.timeOffset = 0
    cell.layer.beginTime = cell.layer.convertTime(CACurrentMediaTime(), from: nil) - concealedTime
    switch reveal {
    case .hidden: host.isHidden = false
    case .opacity: host.alpha = 1
    case .scroll: host.contentOffset.y = 600
    }
    await delivered.wait()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events == [.impression(appID: "sample")])
  }

  @Test(arguments: [true, false])
  func revealingInnerLayerRestartsExpiredOuterPulse(removeRetainedFade: Bool) async throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIView(frame: window.bounds)
    let row = MoreAppsView(configuration: .init(showsTitle: false))
    row.frame = host.bounds
    row.alpha = 0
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
    let inner = CAKeyframeAnimation(keyPath: "opacity")
    if removeRetainedFade {
      inner.beginTime = row.layer.convertTime(CACurrentMediaTime(), from: nil) - 3
      inner.duration = 1
      inner.values = [1, 0]
      inner.fillMode = .forwards
      inner.isRemovedOnCompletion = false
      row.alpha = 1
    } else {
      row.layer.speed = 0
      row.layer.timeOffset = 10
      inner.beginTime = 9
      inner.duration = 4
      inner.values = [0, 0, 1, 1]
    }
    row.layer.add(inner, forKey: "inner")
    let pulse = CAKeyframeAnimation(keyPath: "opacity")
    pulse.duration = pulseDuration
    pulse.repeatCount = .infinity
    pulse.values = [0, 0, 1, 1, 0]
    pulse.keyTimes = [0, 0.5, 0.6, 0.85, 1]
    let start = host.layer.convertTime(CACurrentMediaTime(), from: nil)
    pulse.beginTime = start
    host.layer.add(pulse, forKey: "outer")
    CATransaction.flush()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    // Advance the outer clock past its budget without a timeOffset notification.
    host.layer.beginTime = CACurrentMediaTime() - (start + pulseDuration * 2)
    CATransaction.flush()
    #expect(events.isEmpty)
    #expect(host.layer.presentation()?.opacity == 0)
    if removeRetainedFade {
      #expect(row.layer.animation(forKey: "inner") != nil)
      row.layer.removeAnimation(forKey: "inner")
      row.refreshImpressions()
    } else {
      row.layer.timeOffset = 12
    }
    await delivered.wait()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events == [.impression(appID: "sample")])
  }

  @Test
  func explicitRefreshRechecksPausedReplacementOnce() async throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIView(frame: window.bounds)
    let row = MoreAppsView(configuration: .init(showsTitle: false))
    row.frame = host.bounds
    host.alpha = 0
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
    host.layer.speed = 0
    host.layer.timeOffset = 10
    func replace(with opacity: Float) {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.beginTime = 9
      fade.duration = 2
      fade.fromValue = opacity
      fade.toValue = opacity
      host.layer.add(fade, forKey: "fade")
    }
    replace(with: 0)
    try await Task.sleep(for: .milliseconds(100))
    await row.waitForPendingImpressions()
    #expect(events.isEmpty)
    #expect(host.layer.presentation()?.opacity == 0)
    replace(with: 1)
    row.refreshImpressions()
    await delivered.wait()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events == [.impression(appID: "sample")])
  }

  @Test
  func coveredLoopStopsRecheckingWithoutExplicitFlush() async throws {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIView(frame: window.bounds)
    let card = UIView(frame: host.bounds)
    host.alpha = 0
    window.addSubview(host)
    host.addSubview(card)
    window.isHidden = false
    defer { window.isHidden = true }
    let visibility = MoreAppsVisibility()
    visibility.observeHosts(of: host) { [weak visibility] in
      _ = visibility?.isVisible(card)
    }
    let pulse = CABasicAnimation(keyPath: "opacity")
    pulse.fromValue = 0
    pulse.toValue = 1
    pulse.duration = 0.2
    pulse.repeatCount = .infinity
    card.layer.add(pulse, forKey: "pulse")
    #expect(!visibility.isVisible(card))
    #expect(visibility.hasPendingRecheck)
    let deadline = CACurrentMediaTime() + 2
    while visibility.hasPendingRecheck, CACurrentMediaTime() < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(!visibility.hasPendingRecheck)
  }

  @Test(arguments: [true, false])
  func staticClippingStopsOpacityPolling(retainedPosition: Bool) {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let host = UIScrollView(frame: window.bounds)
    host.contentSize = CGSize(width: 500, height: 1200)
    let row = UIView(frame: CGRect(x: 0, y: 650, width: 500, height: 300))
    let card = UIView(frame: row.bounds)
    window.addSubview(host)
    host.addSubview(row)
    row.addSubview(card)
    window.isHidden = false
    defer { window.isHidden = true }
    if retainedPosition {
      let move = CABasicAnimation(keyPath: "position.x")
      move.beginTime = card.layer.convertTime(CACurrentMediaTime(), from: nil) - 3
      move.duration = 1
      move.fromValue = 0
      move.toValue = card.layer.position.x
      move.fillMode = .forwards
      move.isRemovedOnCompletion = false
      card.layer.add(move, forKey: "finished")
    }
    for view in [row, host] {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 1
      fade.repeatCount = .infinity
      view.layer.add(fade, forKey: "pulse")
    }
    CATransaction.flush()
    if retainedPosition { #expect(card.layer.animation(forKey: "finished") != nil) }
    let visibility = MoreAppsVisibility()
    #expect(!visibility.isVisible(card))
    #expect(!visibility.hasPendingRecheck)
  }

  @Test
  func samplingStopsAfterOverlapBudgetAndRestartsAfterTransition() {
    let sampler = MoreAppsAnimationSampling()
    let layer = CALayer()
    let loop = CABasicAnimation(keyPath: "opacity")
    loop.duration = 1
    loop.repeatCount = .infinity
    let transition = CABasicAnimation(keyPath: "opacity")
    transition.duration = 7
    func check(_ now: Double, transitionActive: Bool = false) -> Bool {
      sampler.prepare(for: "app")
      let first = sampler.needsRecheck(loop, on: layer, key: "first", now: now)
      let second = sampler.needsRecheck(loop, on: layer, key: "second", now: now)
      if transitionActive { _ = sampler.needsRecheck(transition, on: layer, now: now) }
      return sampler.finishPass(now: now) || first || second
    }
    #expect(check(0))
    #expect(check(2.1))
    #expect(!check(5.1))
    #expect(check(6, transitionActive: true))
    #expect(check(7))
    #expect(!check(12.1))
  }

  @Test
  func backgroundNotificationReturnsToMainActor() async {
    let delivered = AsyncTestSignal()
    await Task.detached {
      MoreAppsVisibility.notify {
        MainActor.preconditionIsolated()
        delivered.signal()
      }
    }.value
    await delivered.wait()
  }

  @Test
  func repeatingAncestorsFirstOverlapAfterBothCycles() async {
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
    var times: [CFTimeInterval] = []
    row.snapshotDidApply = { applied.signal() }
    row.onEvent = { event in
      guard case .impression = event else { return }
      times.append(CACurrentMediaTime())
      delivered.signal()
    }
    row.setApps([TestFixtures.app(platforms: [.current])])
    await applied.wait()
    row.layoutIfNeeded()
    await row.waitForPendingImpressions()
    let start = CACurrentMediaTime()
    func pulse(_ layer: CALayer, period: Double, from: Double, to: Double) {
      let animation = CAKeyframeAnimation(keyPath: "opacity")
      animation.values = [0, 0, 1, 0, 0]
      animation.keyTimes = [
        0, NSNumber(value: from / period), NSNumber(value: (from + to) / 2 / period),
        NSNumber(value: to / period), 1,
      ]
      animation.duration = period
      animation.beginTime = layer.convertTime(start, from: nil)
      animation.repeatCount = .infinity
      layer.add(animation, forKey: "pulse")
    }
    pulse(row.layer, period: 1, from: 0.1, to: 0.3)
    pulse(host.layer, period: 1.4, from: 0.65, to: 0.85)
    CATransaction.flush()
    row.refreshImpressions()
    await delivered.wait()
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(times.count == 1)
    #expect((times.first ?? start) - start > 1.4)
  }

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
    reveal.keyTimes = [0, 0.98, 0.99, 1]
    reveal.beginTime = start
    reveal.duration = 1.45
    reveal.fillMode = .forwards
    reveal.isRemovedOnCompletion = false
    host.layer.add(reveal, forKey: "late")
    if !seekWhilePaused {
      let pulse = CAKeyframeAnimation(keyPath: "opacity")
      pulse.values = [0, 0, 1, 0, 0]
      pulse.keyTimes = [0, 0.2, 0.3, 0.4, 1]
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
      host.layer.timeOffset = start + 1.5
    } else {
      host.layer.speed = 1
      host.layer.timeOffset = 0
      host.layer.beginTime = host.layer.convertTime(CACurrentMediaTime(), from: nil) - start
    }
    await delivered.wait()
    #expect(host.layer.convertTime(CACurrentMediaTime(), from: nil) - start > reveal.duration)
    row.refreshImpressions()
    await row.waitForPendingImpressions()
    #expect(events == [.impression(appID: "sample")])
  }

  private let pulseDuration: CFTimeInterval = 0.5
}
