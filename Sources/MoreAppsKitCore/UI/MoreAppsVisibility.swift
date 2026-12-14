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
    var rect = frame
    var view: UIView = list
    while true {
      guard !view.isHidden else { return false }
      let layer = view.layer
      let animated =
        layer.animationKeys()?.contains { key in
          let path = (layer.animation(forKey: key) as? CAPropertyAnimation)?.keyPath ?? key
          return path == "opacity" || path.hasPrefix("position") || path.hasPrefix("transform")
            || path.hasPrefix("bounds")
        } == true
      let displayed: CALayer
      if animated {
        recheckAnimation()
        guard let presentation = layer.presentation() else { return false }
        displayed = presentation
      } else {
        displayed = layer
      }
      guard displayed.opacity > 0 else { return false }
      if view.clipsToBounds || view === window {
        rect = rect.intersection(displayed.bounds)
        guard !rect.isEmpty else { return false }
      }
      if view === window { return true }
      guard let parent = view.superview else { return false }
      rect = displayed.convert(rect, to: displayed.superlayer)
      view = parent
    }
  }
}
