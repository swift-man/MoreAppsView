//
//  MoreAppsVisibility.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

/// Tracks host visibility without taking ownership of a host's scroll delegate.
@MainActor
final class MoreAppsVisibility {
  private var observations: [NSKeyValueObservation] = []
  private var retry: Task<Void, Never>?
  private var onChange: (@MainActor () -> Void)?

  func observeHosts(of row: UIView, changed: @escaping @MainActor () -> Void) {
    observations.removeAll()
    retry?.cancel()
    retry = nil
    onChange = nil
    guard row.window != nil else { return }
    onChange = changed
    var ancestor: UIView? = row
    while let view = ancestor {
      observe(view, \.isHidden, changed)
      observe(view, \.clipsToBounds, changed)
      observations.append(
        view.observe(\.alpha, options: [.old, .new]) { _, change in
          guard (change.oldValue == 0) != (change.newValue == 0) else { return }
          MainActor.assumeIsolated { changed() }
        })
      observe(view, \.bounds, changed)
      observe(view, \.center, changed)
      observe(view, \.frame, changed)
      observe(view, \.transform, changed)
      ancestor = view.superview
    }
  }

  private func observe<Value: Equatable>(
    _ view: UIView, _ key: KeyPath<UIView, Value>, _ changed: @escaping @MainActor () -> Void
  ) {
    observations.append(
      view.observe(key, options: [.old, .new]) { _, change in
        guard change.oldValue != change.newValue else { return }
        MainActor.assumeIsolated { changed() }
      })
  }

  // UIKit writes animation targets immediately. Sample only while a pending
  // impression depends on an animated layer, including its start delay.
  private func recheckAnimation() {
    guard retry == nil else { return }
    retry = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(16))
      guard !Task.isCancelled, let self else { return }
      retry = nil
      onChange?()
    }
  }

  func isVisible(_ frame: CGRect, in list: UICollectionView) -> Bool {
    guard let window = list.window else { return false }
    var polygon = MoreAppsVisiblePolygon(frame)
    var view: UIView = list
    while true {
      guard !view.isHidden else { return false }
      let layer = view.layer
      let animations = (layer.animationKeys() ?? []).compactMap { key -> CAAnimation? in
        guard let animation = layer.animation(forKey: key) else { return nil }
        let path = (animation as? CAPropertyAnimation)?.keyPath ?? key
        guard
          path == "opacity" || path.hasPrefix("position") || path.hasPrefix("transform")
            || path.hasPrefix("bounds")
        else { return nil }
        return animation
      }
      let displayed: CALayer
      if !animations.isEmpty {
        if animations.contains(where: Self.needsRecheck) { recheckAnimation() }
        guard let presentation = layer.presentation() else { return false }
        displayed = presentation
      } else {
        displayed = layer
      }
      guard displayed.opacity > 0 else { return false }
      if view.clipsToBounds || view === window {
        guard polygon.clip(to: displayed.bounds) else { return false }
      }
      if view === window { return true }
      guard let parent = view.superview else { return false }
      polygon.convert { displayed.convert($0, to: displayed.superlayer) }
      view = parent
    }
  }

  // Perpetual effects are sampled on host changes, never on a permanent timer.
  nonisolated static func needsRecheck(_ animation: CAAnimation) -> Bool {
    animation.repeatCount < Float.greatestFiniteMagnitude
      && animation.repeatDuration < Double.greatestFiniteMagnitude
      && animation.duration.isFinite && animation.speed != 0
  }
}
