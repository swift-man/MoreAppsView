//
//  MoreAppsVisibility.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import UIKit

/// Tracks host scrolling without taking ownership of a host's scroll delegate.
@MainActor
final class MoreAppsVisibility {
  private var observations: [NSKeyValueObservation] = []

  func observeHosts(of row: UIView, changed: @escaping @MainActor () -> Void) {
    observations.removeAll()
    guard row.window != nil else { return }
    var ancestor = row.superview
    while let view = ancestor {
      if let scroll = view as? UIScrollView {
        observations.append(
          scroll.observe(\.bounds, options: [.new]) { _, _ in
            MainActor.assumeIsolated { changed() }
          })
      }
      ancestor = view.superview
    }
  }

  static func isVisible(_ frame: CGRect, in list: UICollectionView) -> Bool {
    guard let window = list.window else { return false }
    var rect = frame
    var view: UIView = list
    while true {
      guard !view.isHidden, view.alpha > 0 else { return false }
      if view.clipsToBounds || view === window {
        rect = rect.intersection(view.bounds)
        guard !rect.isEmpty else { return false }
      }
      if view === window { return true }
      guard let parent = view.superview else { return false }
      rect = view.convert(rect, to: parent)
      view = parent
    }
  }
}
