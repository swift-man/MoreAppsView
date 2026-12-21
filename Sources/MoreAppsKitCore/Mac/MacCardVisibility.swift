//
//  MacCardVisibility.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import SwiftUI

  /// AppKit's visibleRect includes clipping by enclosing scroll views.
  @MainActor
  struct MacCardVisibility: NSViewRepresentable {
    let session: Int
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
      view.report = onChange
      view.session = session
      view.schedule()
    }

    static func dismantleNSView(_ view: Probe, coordinator: ()) {
      view.report = nil
      view.stopObserving()
    }

    final class Probe: NSView {
      var report: ((Bool) -> Void)?
      var session = 0
      private var scheduled = false
      private var lastSession: Int?
      private var lastVisible = false
      private var observations: [NSKeyValueObservation] = []

      func stopObserving() {
        NotificationCenter.default.removeObserver(self)
        observations.removeAll()
      }

      private func observeAlpha<T: NSObject>(_ object: T, _ key: KeyPath<T, CGFloat>) {
        observations.append(
          object.observe(key, options: [.old, .new]) { [weak self] _, change in
            guard (change.oldValue == 0) != (change.newValue == 0) else { return }
            Task { @MainActor [weak self] in self?.schedule() }
          })
      }

      private var hasVisibleAlpha: Bool {
        guard let window, window.alphaValue > 0 else { return false }
        var ancestor: NSView? = self
        while let view = ancestor {
          guard view.alphaValue > 0 else { return false }
          ancestor = view.superview
        }
        return true
      }

      override func hitTest(_ point: NSPoint) -> NSView? { nil }

      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshObservers()
      }

      override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        refreshObservers()
      }

      override func viewDidHide() {
        super.viewDidHide()
        schedule()
      }

      override func viewDidUnhide() {
        super.viewDidUnhide()
        schedule()
      }

      private func refreshObservers() {
        let center = NotificationCenter.default
        stopObserving()
        if let window {
          observeAlpha(window, \.alphaValue)
          center.addObserver(
            self, selector: #selector(schedule), name: NSWindow.didChangeOcclusionStateNotification, object: window)
          var ancestor: NSView? = self
          while let view = ancestor {
            observeAlpha(view, \.alphaValue)
            // Moving a host inside a clipping ancestor need not trigger layout.
            center.addObserver(
              self, selector: #selector(schedule), name: NSView.frameDidChangeNotification, object: view)
            center.addObserver(
              self, selector: #selector(schedule), name: NSView.boundsDidChangeNotification, object: view)
            ancestor = view.superview
          }
        }
        schedule()
      }

      override func layout() {
        super.layout()
        schedule()
      }

      @objc func schedule() {
        guard !scheduled else { return }
        scheduled = true
        Task { @MainActor [weak self] in
          guard let self else { return }
          scheduled = false
          let visible =
            window?.isVisible == true && window?.occlusionState.contains(.visible) == true
            && !isHiddenOrHasHiddenAncestor && bounds.intersects(visibleRect) && hasVisibleAlpha
          guard lastSession != session || lastVisible != visible else { return }
          lastSession = session
          lastVisible = visible
          report?(visible)
        }
      }
    }
  }
#endif
