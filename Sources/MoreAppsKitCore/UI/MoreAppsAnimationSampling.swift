//
//  MoreAppsAnimationSampling.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

@MainActor
final class MoreAppsAnimationSampling {
  private struct Run: Hashable {
    let layer: ObjectIdentifier
    let start: Double
    let cycle: Double
  }

  private var deadlines: [Run: Double] = [:]

  static func affectsVisibility(_ animation: CAAnimation, fallback: String = "") -> Bool {
    if let group = animation as? CAAnimationGroup {
      return group.animations?.contains { affectsVisibility($0) } == true
    }
    let path = (animation as? CAPropertyAnimation)?.keyPath ?? fallback
    return path == "opacity" || path.hasPrefix("position") || path.hasPrefix("transform")
      || path.hasPrefix("bounds")
  }

  // Retained animations still affect presentation after their active interval ends.
  func needsRecheck(_ animation: CAAnimation, on layer: CALayer, now: CFTimeInterval = CACurrentMediaTime())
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
    let elapsed = (local - animation.beginTime) * Double(animation.speed) + animation.timeOffset
    if animation.repeatCount >= Float.greatestFiniteMagnitude
      || animation.repeatDuration >= Double.greatestFiniteMagnitude
    {
      // Start the budget at first observation, even for an already-running effect.
      guard cycle > 0 else { return false }
      let run = Run(layer: ObjectIdentifier(layer), start: animation.beginTime, cycle: cycle)
      let progress = speed > 0 ? elapsed : -elapsed
      if deadlines[run] == nil { deadlines[run] = max(0, progress) + cycle }
      return progress < (deadlines[run] ?? progress)
    }
    return speed > 0 ? elapsed < span : elapsed > 0
  }
}
