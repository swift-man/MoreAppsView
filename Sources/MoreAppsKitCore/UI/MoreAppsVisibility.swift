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
  private let sampling = NSMapTable<UIView, MoreAppsAnimationSampling>.weakToStrongObjects()

  func resetSampling() {
    sampling.removeAllObjects()
  }

  func observeHosts(of row: UIView, changed: @escaping @MainActor () -> Void) {
    observations.removeAll()
    resetSampling()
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
      observations.append(
        view.layer.observe(\.speed, options: [.old, .new]) { _, change in
          guard change.oldValue != change.newValue else { return }
          MainActor.assumeIsolated { changed() }
        })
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

  func isVisible(_ card: UIView, appID: String? = nil) -> Bool {
    guard let window = card.window else { return false }
    var polygon = MoreAppsVisiblePolygon(card.bounds)
    var view = card
    while true {
      guard !view.isHidden else { return false }
      let layer = view.layer
      let animations = (layer.animationKeys() ?? []).compactMap { key -> (String, CAAnimation)? in
        guard let animation = layer.animation(forKey: key),
          MoreAppsAnimationSampling.affectsVisibility(animation, fallback: key)
        else { return nil }
        return (key, animation)
      }
      let displayed: CALayer
      if !animations.isEmpty {
        let sample = sampling.object(forKey: card) ?? MoreAppsAnimationSampling()
        sampling.setObject(sample, forKey: card)
        sample.prepare(for: appID)
        for (key, animation) in animations where sample.needsRecheck(animation, on: layer, key: key) {
          recheckAnimation()
        }
        guard let presentation = layer.presentation() else { return false }
        displayed = presentation
      } else {
        displayed = layer
      }
      // A retained fade to zero can leave a tiny interpolation residue on the presentation layer.
      guard displayed.opacity > (displayed === layer ? 0 : 0.0001) else { return false }
      if view === card { polygon = MoreAppsVisiblePolygon(displayed.bounds) }
      if view.clipsToBounds || view === window {
        guard polygon.clip(to: displayed.bounds) else { return false }
      }
      if view === window { return true }
      guard let parent = view.superview else { return false }
      polygon.convert { displayed.convert($0, to: displayed.superlayer) }
      view = parent
    }
  }
}
