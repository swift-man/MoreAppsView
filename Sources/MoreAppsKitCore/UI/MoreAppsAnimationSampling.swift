//
//  MoreAppsAnimationSampling.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import UIKit

  @MainActor
  final class MoreAppsAnimationSampling {
    private struct Registration: Hashable {
      let layer: ObjectIdentifier
      let key: String
    }

    private struct Run {
      weak var animation: CAAnimation?
      let deadline: Double
      let wallDeadline: Double
      let period: Double
      let delay: Double
    }

    private struct Transition {
      weak var animation: CAAnimation?
      let deadline: Double
    }

    private static let samplingLimit: Double = 60
    private var transitions: [Registration: Transition] = [:]
    private var previousTransitionDeadline: Double?
    private var runs: [Registration: Run] = [:]
    private var appID: String?
    private var runningLoops: [Registration: Run] = [:]
    private let pendingStarts = NSMapTable<CAAnimation, NSNumber>(
      keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
    private var transitionDeadline: Double?
    private(set) var hasMovingGeometry = false
    private var overlapDeadline: Double?

    func prepare(for id: String?) {
      runningLoops.removeAll(keepingCapacity: true)
      transitionDeadline = nil
      hasMovingGeometry = false
      guard id != appID else { return }
      appID = id
      transitions.removeAll()
      previousTransitionDeadline = nil
      pendingStarts.removeAllObjects()
      runs.removeAll()
      overlapDeadline = nil
    }

    // A finite transition can reveal a loop after its original budget expired.
    func finishPass(now: Double = CACurrentMediaTime()) -> Bool {
      let finiteTransition = transitionDeadline != nil
      let transitionEnded = !finiteTransition && now < (previousTransitionDeadline ?? now)
      previousTransitionDeadline = transitionDeadline
      if transitionEnded || runs.count != runningLoops.count {
        // Removing a blocker can reveal a survivor after its old cycle expired.
        // Restart from this pass, not from a later host refresh.
        runs = runningLoops
        overlapDeadline = nil
        if runningLoops.count == 1 { return true }
      }
      guard runningLoops.count > 1 else {
        overlapDeadline = nil
        return finiteTransition
      }
      if overlapDeadline == nil {
        overlapDeadline = now + overlapWindow()
      }
      return finiteTransition || now < (overlapDeadline ?? now)
    }

    // Cover a joint cycle at millisecond precision. Bound the extra polling
    // for incommensurate periods and effects that never reveal the card.
    private func overlapWindow() -> Double {
      let limit = Int(Self.samplingLimit * 1000)
      var joint = 1
      var delay = 0.0
      for run in runningLoops.values {
        let period = max(1, Int(min(Double(limit), (run.period * 1000).rounded())))
        var a = joint
        var b = period
        while b != 0 { (a, b) = (b, a % b) }
        joint = min(limit, joint / a * period)
        delay = max(delay, run.delay)
      }
      return min(Self.samplingLimit, delay + max(5, Double(joint) / 1000))
    }

    static func changesOpacity(_ animation: CAAnimation, fallback: String = "") -> Bool {
      if let group = animation as? CAAnimationGroup {
        return group.animations?.contains { changesOpacity($0) } == true
      }
      return ((animation as? CAPropertyAnimation)?.keyPath ?? fallback) == "opacity"
    }

    static func changesGeometry(_ animation: CAAnimation, fallback: String = "") -> Bool {
      if let group = animation as? CAAnimationGroup {
        return group.animations?.contains { changesGeometry($0) } == true
      }
      let path = (animation as? CAPropertyAnimation)?.keyPath ?? fallback
      return path != "opacity" && affectsVisibility(animation, fallback: fallback)
    }

    static func affectsVisibility(_ animation: CAAnimation, fallback: String = "") -> Bool {
      if let group = animation as? CAAnimationGroup {
        return group.animations?.contains { affectsVisibility($0) } == true
      }
      let path = (animation as? CAPropertyAnimation)?.keyPath ?? fallback
      return path == "opacity" || path.hasPrefix("position") || path.hasPrefix("transform")
        || path.hasPrefix("bounds") || path.hasPrefix("anchorPoint") || path.hasPrefix("sublayerTransform")
    }

    // Retained animations still affect presentation after their active interval ends.
    func needsRecheck(
      _ animation: CAAnimation, on layer: CALayer, key: String = "", now: CFTimeInterval = CACurrentMediaTime()
    )
      -> Bool
    {
      guard animation.duration.isFinite, animation.speed != 0 else { return false }
      var speed = Double(animation.speed)
      var ancestor: CALayer? = layer
      while let current = ancestor {
        speed *= Double(current.speed)
        ancestor = current.superlayer
      }
      guard speed.isFinite, speed != 0 else { return false }
      let cycle = animation.duration * (animation.autoreverses ? 2 : 1)
      let span =
        animation.repeatDuration > 0
        ? animation.repeatDuration
        : cycle * (animation.repeatCount > 0 ? Double(animation.repeatCount) : 1)
      let local = layer.convertTime(now, from: nil)
      // Before the transaction commits, zero is not the layer's time origin.
      // Keep a stable fallback so repeated reads cannot restart the clock.
      var begin = animation.beginTime
      if begin == 0 {
        if let start = pendingStarts.object(forKey: animation) {
          begin = start.doubleValue
        } else {
          begin = local
          pendingStarts.setObject(NSNumber(value: local), forKey: animation)
        }
      }
      let elapsed = (local - begin) * Double(animation.speed) + animation.timeOffset
      if animation.repeatCount >= Float.greatestFiniteMagnitude
        || animation.repeatDuration >= Double.greatestFiniteMagnitude
      {
        // Start the budget at first observation, even for an already-running effect.
        guard cycle > 0, speed > 0 || elapsed > 0 else { return false }
        // A loop can still move during another effect's extended sampling window.
        if Self.changesGeometry(animation, fallback: key) { hasMovingGeometry = true }
        let registration = Registration(layer: ObjectIdentifier(layer), key: key)
        let progress = speed > 0 ? elapsed : -elapsed
        // Reverse playback starts at the current position, not after a delay.
        // Stop at local time zero even if less than one cycle remains.
        let delay = speed > 0 ? max(0, -elapsed) : 0
        let fresh = Run(
          animation: animation, deadline: speed > 0 ? max(0, elapsed) + cycle : min(0, progress + cycle),
          wallDeadline: now + Self.samplingLimit,
          period: cycle / abs(speed), delay: delay / abs(speed))
        runningLoops[registration] = fresh
        if let run = runs[registration], run.animation === animation {
          return now < run.wallDeadline && progress < run.deadline
        }
        overlapDeadline = nil
        runs[registration] = fresh
        return true
      }
      guard speed > 0 ? elapsed < span : elapsed > 0 else { return false }
      // Clipping must not discard the deadline of an effect that is still moving.
      if Self.changesGeometry(animation, fallback: key) { hasMovingGeometry = true }
      let registration = Registration(layer: ObjectIdentifier(layer), key: key)
      if transitions[registration]?.animation !== animation {
        transitions = transitions.filter { $0.value.animation != nil }
        transitions[registration] = Transition(animation: animation, deadline: now + Self.samplingLimit)
      }
      // Exhausting a budget is not a transition ending. Do not rearm loops
      // merely because an unchanged, still active effect reached its limit.
      guard let transition = transitions[registration], now < transition.deadline else { return false }
      transitionDeadline = max(transitionDeadline ?? now, transition.deadline)
      return true
    }
  }
#endif
