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
      NotificationCenter.default.removeObserver(view)
    }

    final class Probe: NSView {
      var report: ((Bool) -> Void)?
      var session = 0
      private var scheduled = false
      private var lastSession: Int?
      private var lastVisible = false

      override func hitTest(_ point: NSPoint) -> NSView? { nil }

      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self)
        if let window {
          center.addObserver(
            self, selector: #selector(schedule), name: NSWindow.didChangeOcclusionStateNotification, object: window)
          var ancestor = superview
          while let view = ancestor {
            if let clip = view as? NSClipView {
              center.addObserver(
                self, selector: #selector(schedule), name: NSView.boundsDidChangeNotification, object: clip)
            }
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
            && !isHiddenOrHasHiddenAncestor && bounds.intersects(visibleRect)
          guard lastSession != session || lastVisible != visible else { return }
          lastSession = session
          lastVisible = visible
          report?(visible)
        }
      }
    }
  }
#endif
