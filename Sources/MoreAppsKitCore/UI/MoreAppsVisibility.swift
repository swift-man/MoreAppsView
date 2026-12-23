//
//  MoreAppsVisibility.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import UIKit

  /// Tracks host visibility without taking ownership of a host's scroll delegate.
  @MainActor
  final class MoreAppsVisibility: NSObject {
    private var hosts: [ObjectIdentifier] = []
    private weak var scene: UIWindowScene?
    private var observations: [NSKeyValueObservation] = []
    private var retry: Task<Void, Never>?
    var hasPendingRecheck: Bool { retry != nil }
    var isObserving: Bool { !observations.isEmpty }
    private var onChange: (@MainActor () -> Void)?
    private let sampling = NSMapTable<UIView, MoreAppsAnimationSampling>.weakToStrongObjects()
    private static let recheckInterval: CFTimeInterval = 0.016
    // A chosen value, not a measured one: three missed rechecks.
    private static let stallThreshold: CFTimeInterval = 0.05
    private let stallRecoveryLimit: CFTimeInterval
    private var stallRecoveryDeadline: CFTimeInterval?
    private var armedRecheckDue: CFTimeInterval?
    private var wokenRecheckDue: CFTimeInterval?

    private let now: @MainActor () -> CFTimeInterval

    init(
      stallRecoveryLimit: CFTimeInterval = 10, now: @escaping @MainActor () -> CFTimeInterval = { CACurrentMediaTime() }
    ) {
      self.stallRecoveryLimit = stallRecoveryLimit
      self.now = now
    }

    // A new sampling context also gets a new stall recovery budget.
    func resetSampling() {
      stallRecoveryDeadline = nil
      wokenRecheckDue = nil
      // A recheck armed earlier still wakes in the new context. Only a delay
      // from here on counts against it.
      if let due = armedRecheckDue { armedRecheckDue = max(due, now()) }
      discardSamples()
    }

    // The owner ended the check a wake-up asked for, or skipped it. A later
    // check must not measure its delay from that wake-up.
    func forgetWokenRecheck() {
      wokenRecheckDue = nil
    }

    private func discardSamples() {
      if sampling.count > 0 { sampling.removeAllObjects() }
    }

    func stopObserving() {
      NotificationCenter.default.removeObserver(self, name: UIScene.didActivateNotification, object: scene)
      scene = nil
      hosts.removeAll()
      observations.removeAll()
      resetSampling()
      retry?.cancel()
      retry = nil
      armedRecheckDue = nil
      onChange = nil
    }

    func observeHosts(of row: UIView, changed: @escaping @MainActor @Sendable () -> Void) {
      var chain: [UIView] = []
      var ancestor: UIView? = row.window == nil ? nil : row
      while let view = ancestor {
        chain.append(view)
        ancestor = view.superview
      }
      let ids = chain.map(ObjectIdentifier.init)
      let currentScene = row.window?.windowScene
      guard ids != hosts || currentScene !== scene else { return }
      stopObserving()
      guard row.window != nil else { return }
      hosts = ids
      scene = currentScene
      if let scene {
        NotificationCenter.default.addObserver(
          self, selector: #selector(sceneActivated(_:)), name: UIScene.didActivateNotification, object: scene)
      }
      onChange = changed
      // A new viewport can intersect a different phase of a previously sampled loop.
      let viewportChanged: @MainActor @Sendable () -> Void = { [weak self] in
        self?.resetSampling()
        changed()
      }
      let timingChanged: @MainActor @Sendable () -> Void = { [weak self] in
        viewportChanged()
        // A paused layer can publish its new presentation after the current transaction.
        self?.recheckAfterLayerChange()
      }
      for view in chain {
        observe(view, \.isHidden, viewportChanged)
        observe(view, \.clipsToBounds, viewportChanged)
        observeOpacity(view, \.alpha, changed)
        observe(view, \.bounds, viewportChanged)
        observe(view, \.center, viewportChanged)
        observe(view, \.frame, viewportChanged)
        observe(view, \.transform, viewportChanged)
        observe(view.layer, \.isHidden, viewportChanged)
        observe(view.layer, \.masksToBounds, viewportChanged)
        observe(view.layer, \.position, viewportChanged)
        observe(view.layer, \.bounds, viewportChanged)
        observeOpacity(view.layer, \.opacity, changed)
        for key in [\CALayer.transform, \CALayer.sublayerTransform] {
          observations.append(
            view.layer.observe(key, options: []) { _, _ in
              Self.notify(viewportChanged)
            })
        }
        observe(view.layer, \.anchorPoint, viewportChanged)
        observe(view.layer, \.beginTime, timingChanged)
        observe(view.layer, \.timeOffset, timingChanged)
        observe(view.layer, \.speed, timingChanged)
      }
    }

    @objc private func sceneActivated(_ notification: Notification) {
      resetSampling()
      onChange?()
    }

    static func allowsImpressions(in state: UIScene.ActivationState?) -> Bool {
      // Legacy windows and isolated UIKit tests can operate without a scene.
      state == nil || state == .foregroundActive
    }

    nonisolated static func notify(_ changed: @escaping @MainActor @Sendable () -> Void) {
      if Thread.isMainThread {
        MainActor.assumeIsolated { changed() }
      } else {
        Task { @MainActor in changed() }
      }
    }

    private func observeOpacity<Root: NSObject, Value: BinaryFloatingPoint>(
      _ view: Root, _ key: KeyPath<Root, Value>, _ changed: @escaping @MainActor @Sendable () -> Void
    ) {
      observations.append(
        view.observe(key, options: [.old, .new]) { [weak self] _, change in
          guard let old = change.oldValue, let new = change.newValue, (old == 0) != (new == 0) else { return }
          let revealed = old == 0
          Self.notify { [weak self] in
            if revealed { self?.resetSampling() }
            changed()
          }
        })
    }

    private func observe<Root: NSObject, Value: Equatable>(
      _ view: Root, _ key: KeyPath<Root, Value>, _ changed: @escaping @MainActor @Sendable () -> Void
    ) {
      observations.append(
        view.observe(key, options: [.old, .new]) { _, change in
          guard change.oldValue != change.newValue else { return }
          Self.notify(changed)
        })
    }

    // A paused effect cannot drive polling. Check its presentation once after
    // the current transaction, even if another animation retry is about to fire.
    func recheckAfterLayerChange() {
      guard onChange != nil else { return }
      retry?.cancel()
      retry = nil
      armedRecheckDue = nil
      recheckAnimation()
    }

    // UIKit writes animation targets immediately. Sample only while a pending
    // impression depends on an animated layer, including its start delay.
    private func recheckAnimation() {
      guard retry == nil else { return }
      armedRecheckDue = now() + Self.recheckInterval
      retry = Task { @MainActor [weak self] in
        try? await Task.sleep(for: .seconds(Self.recheckInterval))
        guard !Task.isCancelled, let self else { return }
        retry = nil
        // Only the check this wake-up asks for may judge its delay. An earlier,
        // unrelated check must not consume the due time.
        wokenRecheckDue = armedRecheckDue
        armedRecheckDue = nil
        onChange?()
      }
    }

    // A loop is sampled for one cycle. A stalled main actor skips phases of that
    // cycle, so sample it again. Judge the delay when a sample is taken, because
    // the owner may check on a later turn than the wake-up, or skip the check
    // while its row is hidden. The budget starts at the first stall and lasts
    // until the next sampling context, which also forgets a skipped wake-up.
    // One wake-up checks several cards, so the due time stays until a sample is
    // late or the owner ends the check.
    private func restartSamplingAfterStall() {
      guard let due = wokenRecheckDue else { return }
      let now = now()
      guard now - due > Self.stallThreshold else { return }
      wokenRecheckDue = nil
      let deadline = stallRecoveryDeadline ?? now + stallRecoveryLimit
      stallRecoveryDeadline = deadline
      if now < deadline { discardSamples() }
    }

    func isVisible(_ card: UIView, appID: String? = nil) -> Bool {
      restartSamplingAfterStall()
      guard let window = card.window, Self.allowsImpressions(in: window.windowScene?.activationState) else {
        return false
      }
      // Collect all active effects before any opacity or clipping test can short-circuit.
      var chain: [(view: UIView, animated: Bool)] = []
      var sampler: MoreAppsAnimationSampling?
      var needsRetry = false
      var view = card
      while true {
        guard !view.isHidden, !view.layer.isHidden else {
          sampling.removeObject(forKey: card)
          return false
        }
        let layer = view.layer
        let animations = (layer.animationKeys() ?? []).compactMap { key -> (String, CAAnimation)? in
          guard let animation = layer.animation(forKey: key),
            MoreAppsAnimationSampling.affectsVisibility(animation, fallback: key)
          else { return nil }
          return (key, animation)
        }
        // Only observed hosts can wake us when their static opacity changes.
        if layer.opacity == 0, hosts.contains(ObjectIdentifier(view)),
          !animations.contains(where: { MoreAppsAnimationSampling.changesOpacity($0.1, fallback: $0.0) })
        {
          sampling.removeObject(forKey: card)
          return false
        }
        if !animations.isEmpty {
          let sample = sampler ?? sampling.object(forKey: card) ?? MoreAppsAnimationSampling()
          if sampler == nil {
            sampler = sample
            sampling.setObject(sample, forKey: card)
            sample.prepare(for: appID)
          }
          for (key, animation) in animations {
            if sample.needsRecheck(animation, on: layer, key: key) { needsRetry = true }
          }
        }
        chain.append((view, !animations.isEmpty))
        if view === window { break }
        guard let parent = view.superview else { return false }
        view = parent
      }
      if sampler?.finishPass() == true { needsRetry = true }
      var opaque = true
      defer { if needsRetry { recheckAnimation() } }
      var polygon = MoreAppsVisiblePolygon(card.bounds)
      for (view, animated) in chain {
        let layer = view.layer
        let presentation = animated ? layer.presentation() : nil
        if animated && presentation == nil { opaque = false }
        let displayed = presentation ?? layer
        // A retained fade to zero can leave a tiny interpolation residue on the presentation layer.
        if displayed.opacity <= (displayed === layer ? 0 : 0.0001) { opaque = false }
        if view === card { polygon = MoreAppsVisiblePolygon(displayed.bounds) }
        if view.clipsToBounds || layer.masksToBounds || view === window {
          guard polygon.clip(to: displayed.bounds) else {
            if sampler?.hasMovingGeometry != true {
              needsRetry = false
              sampling.removeObject(forKey: card)
            }
            return false
          }
        }
        if view === window {
          if opaque { needsRetry = false }
          return opaque
        }
        guard let parent = view.superview else { return false }
        // A parent's sublayerTransform acts on the child-to-parent conversion.
        let source =
          parent.layer.animationKeys()?.isEmpty == false
          ? layer.presentation() ?? displayed : displayed
        polygon.convert { source.convert($0, to: source.superlayer) }
      }
      return false
    }
  }
#endif
