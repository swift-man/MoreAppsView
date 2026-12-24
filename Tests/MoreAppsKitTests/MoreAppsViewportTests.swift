//
//  MoreAppsViewportTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import MoreAppsKit
  import Testing
  import UIKit

  @testable import MoreAppsKitCore

  #if os(iOS)
    extension MoreAppsView {
      var viewportSubviews: [UIView] {
        subviews.compactMap { $0 as? UIScrollView }.first?.subviews ?? []
      }
    }
  #endif

  @MainActor
  struct MoreAppsViewportTests {
    #if os(iOS)
      @Test(arguments: [true, false])
      func fillStackPreservesNaturalRowHeight(showsTitle: Bool) {
        let row = MoreAppsView(configuration: .init(title: "Apps", showsTitle: showsTitle, hidesWhenEmpty: false))
        row.frame = CGRect(x: 0, y: 0, width: 500, height: 500)
        row.layoutIfNeeded()
        let natural = row.systemLayoutSizeFitting(
          CGSize(width: 500, height: 0), withHorizontalFittingPriority: .required,
          verticalFittingPriority: .fittingSizeLevel
        ).height
        let label = UILabel()
        label.text = "Sibling"
        let stack = UIStackView(arrangedSubviews: [row, label])
        stack.axis = .vertical
        stack.distribution = .fill
        for delta: CGFloat in [50, -5] {
          let height = natural + label.intrinsicContentSize.height + delta
          stack.frame = CGRect(x: 0, y: 0, width: 500, height: height)
          stack.layoutIfNeeded()
          #expect(abs(row.bounds.height - natural) < 1)
          #expect(abs(label.bounds.height - (height - natural)) < 1)
        }
      }
    #endif

    enum Reveal: CaseIterable, Sendable {
      case hidden, opacity, position, transform, clipping, layerTransform, layerOpacity
    }

    #if os(iOS)
      @Test(arguments: Reveal.allCases)
      func revealingHostWithoutScrollingRecordsOnce(change: Reveal) async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let host = UIView(frame: window.bounds)
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        row.frame = host.bounds
        if change == .clipping {
          host.frame.size.height = 50
          row.frame.origin.y = 80
        }
        window.addSubview(host)
        host.addSubview(row)
        window.isHidden = false
        defer { window.isHidden = true }
        func setVisible(_ visible: Bool) {
          switch change {
          case .hidden: host.isHidden = !visible
          case .layerOpacity: host.layer.opacity = visible ? 1 : 0
          case .layerTransform:
            host.layer.transform = visible ? CATransform3DIdentity : CATransform3DMakeTranslation(1000, 0, 0)
          case .clipping: host.clipsToBounds = !visible
          case .opacity: host.alpha = visible ? 1 : 0
          case .position: host.center.x = visible ? 250 : 1000
          case .transform:
            host.transform = visible ? .identity : CGAffineTransform(translationX: 1000, y: 0)
          }
        }
        setVisible(false)
        let applied = AsyncTestSignal()
        var events: [MoreAppsEvent] = []
        row.snapshotDidApply = { applied.signal() }
        row.onEvent = { events.append($0) }
        row.setApps([TestFixtures.app(platforms: [.current])])
        await applied.wait()
        row.layoutIfNeeded()
        await row.waitForPendingImpressions()
        #expect(events.isEmpty)
        setVisible(true)
        await row.waitForPendingImpressions()
        #expect(events == [.impression(appID: "sample")])
        setVisible(false)
        await row.waitForPendingImpressions()
        setVisible(true)
        await row.waitForPendingImpressions()
        #expect(events == [.impression(appID: "sample")])
      }
    #endif

    @Test
    func rotatedCardRequiresMoreThanBoundingBoxOverlap() {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
      let host = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
      let list = UICollectionView(frame: host.bounds, collectionViewLayout: UICollectionViewFlowLayout())
      window.addSubview(host)
      host.addSubview(list)
      window.isHidden = false
      defer { window.isHidden = true }
      let visibility = MoreAppsVisibility()
      host.transform = CGAffineTransform(rotationAngle: .pi / 4)
      host.center = CGPoint(x: -50, y: -50)
      #expect(list.convert(list.bounds, to: window).intersects(window.bounds))
      #expect(!visibility.isVisible(list))
      host.center = CGPoint(x: -30, y: -30)
      #expect(visibility.isVisible(list))
    }

    @Test
    func perpetualEffectsSampleOneCycleFromFirstObservation() {
      let sampling = MoreAppsAnimationSampling()
      let layer = CALayer()
      let animation = CABasicAnimation(keyPath: "opacity")
      animation.duration = 1
      #expect(sampling.needsRecheck(animation, on: layer, now: 0.5))
      animation.repeatCount = .infinity
      #expect(sampling.needsRecheck(animation, on: layer, now: 5.5))
      #expect(!sampling.needsRecheck(animation, on: layer, now: 6.5))
      animation.repeatCount = 0
      animation.repeatDuration = .infinity
      #expect(!sampling.needsRecheck(animation, on: layer, now: 7))
    }

    @Test
    func replacementRegistrationAndReusedCellGetFreshCycles() throws {
      let sampling = MoreAppsAnimationSampling()
      let layer = CALayer()
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.beginTime = 10
      fade.duration = 1
      fade.repeatCount = .infinity
      layer.add(fade, forKey: "pulse")
      let first = try #require(layer.animation(forKey: "pulse"))
      sampling.prepare(for: "first")
      #expect(sampling.needsRecheck(first, on: layer, key: "pulse", now: 11))
      #expect(!sampling.needsRecheck(first, on: layer, key: "pulse", now: 12))
      #expect(sampling.needsRecheck(first, on: layer, key: "other", now: 12))
      layer.add(fade, forKey: "pulse")
      let replacement = try #require(layer.animation(forKey: "pulse"))
      #expect(sampling.needsRecheck(replacement, on: layer, key: "pulse", now: 13))
      sampling.prepare(for: "first")
      #expect(!sampling.needsRecheck(replacement, on: layer, key: "pulse", now: 14))
      sampling.prepare(for: "second")
      #expect(sampling.needsRecheck(replacement, on: layer, key: "pulse", now: 14))
    }

    @Test
    func onlyActiveScenesAllowImpressions() {
      #expect(MoreAppsVisibility.allowsImpressions(in: nil))
      #expect(MoreAppsVisibility.allowsImpressions(in: .foregroundActive))
      #expect(!MoreAppsVisibility.allowsImpressions(in: .foregroundInactive))
      let background = UIScene.ActivationState.background
      #expect(!MoreAppsVisibility.allowsImpressions(in: background))
      #expect(!MoreAppsVisibility.allowsImpressions(in: .unattached))
    }

    @Test(arguments: ["anchorPoint", "anchorPoint.x", "sublayerTransform", "sublayerTransform.translation.x"])
    func layerGeometryAffectsVisibility(path: String) {
      #expect(MoreAppsAnimationSampling.affectsVisibility(CABasicAnimation(keyPath: path)))
    }

    #if os(iOS)
      @Test(arguments: [true, false])
      func explicitRefreshDetectsLateLayerAnimationOnce(moveAnchor: Bool) async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let host = UIView(frame: window.bounds)
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        row.frame = host.bounds
        if moveAnchor {
          host.layer.anchorPoint.x = 2
        } else {
          host.alpha = 0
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
        await row.waitForPendingImpressions()
        #expect(events.isEmpty)
        let pulse = CAKeyframeAnimation(keyPath: moveAnchor ? "anchorPoint.x" : "opacity")
        pulse.values = moveAnchor ? [2, 2, 0.5, 0.5, 2] : [0, 0, 1, 1, 0]
        pulse.duration = 1
        host.layer.add(pulse, forKey: "entrance")
        row.refreshImpressions()
        await delivered.wait()
        row.refreshImpressions()
        await row.waitForPendingImpressions()
        #expect(moveAnchor ? host.layer.anchorPoint.x == 2 : host.alpha == 0)
        #expect(events == [.impression(appID: "sample")])
      }
    #endif

    @Test
    func retainedAnimationStopsAtLocalEndAndDuringAncestorPause() throws {
      let sampling = MoreAppsAnimationSampling()
      let parent = CALayer()
      let layer = CALayer()
      parent.addSublayer(layer)
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 1
      fade.toValue = 0
      fade.duration = 2
      fade.beginTime = 10
      fade.isRemovedOnCompletion = false
      fade.fillMode = .forwards
      layer.add(fade, forKey: "fade")
      let retained = try #require(layer.animation(forKey: "fade"))
      #expect(sampling.needsRecheck(retained, on: layer, now: 11))
      parent.speed = 0
      parent.timeOffset = 11
      #expect(!sampling.needsRecheck(retained, on: layer, now: 11))
      parent.speed = 1
      parent.timeOffset = 0
      #expect(!sampling.needsRecheck(retained, on: layer, now: 12))
      #expect(layer.animation(forKey: "fade") != nil)
    }

    enum Transition: CaseIterable, Sendable {
      case hostFade, cellFade, cellSlide, groupedFade, repeatingFade
    }

    #if os(iOS)
      @Test(arguments: Transition.allCases)
      func delayedTransitionWaitsForDisplayedCell(transition: Transition) async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let host = UIView(frame: window.bounds)
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        row.frame = host.bounds
        host.isHidden = true
        window.addSubview(host)
        host.addSubview(row)
        window.isHidden = false
        defer { window.isHidden = true }
        let applied = AsyncTestSignal()
        let delivered = AsyncTestSignal()
        var events: [MoreAppsEvent] = []
        var deliveredLayerTime: CFTimeInterval?
        row.snapshotDidApply = { applied.signal() }
        row.onEvent = { [weak host] in
          events.append($0)
          deliveredLayerTime = host?.layer.convertTime(CACurrentMediaTime(), from: nil)
          delivered.signal()
        }
        row.setApps([TestFixtures.app(platforms: [.current])])
        await applied.wait()
        row.layoutIfNeeded()
        await row.waitForPendingImpressions()
        let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
        let cell = try #require(list.cellForItem(at: IndexPath(item: 0, section: 0)))
        let target: UIView = transition == .hostFade ? host : cell
        if transition == .cellSlide {
          target.transform = CGAffineTransform(translationX: 1000, y: 0)
        } else {
          target.alpha = 0
        }
        host.isHidden = false
        CATransaction.flush()
        await row.waitForPendingImpressions()
        #expect(events.isEmpty)
        // Hold the layer clock inside the delay, even on a slow test runner.
        let pausedTime = host.layer.convertTime(CACurrentMediaTime(), from: nil)
        host.layer.speed = 0
        host.layer.timeOffset = pausedTime
        if transition == .groupedFade || transition == .repeatingFade {
          let fade = CAKeyframeAnimation(keyPath: "opacity")
          fade.values = [0, 0, 1]
          fade.keyTimes = [0, 0.5, 1]
          fade.duration = 0.6
          let group = CAAnimationGroup()
          group.animations = [fade]
          group.duration = fade.duration
          group.beginTime = pausedTime
          if transition == .repeatingFade { group.repeatCount = .infinity }
          target.alpha = 1
          target.layer.add(group, forKey: "entrance")
        } else {
          UIView.animate(withDuration: 0.2, delay: 0.5, options: []) {
            if transition == .cellSlide {
              target.transform = .identity
            } else {
              target.alpha = 1
            }
          }
        }
        CATransaction.flush()
        await row.waitForPendingImpressions()
        let displayed = try #require(target.layer.presentation())
        if transition == .cellSlide {
          #expect(displayed.transform.m41 > list.bounds.width)
        } else {
          #expect(displayed.opacity == 0)
        }
        #expect(events.isEmpty)
        host.layer.speed = 1
        host.layer.timeOffset = 0
        host.layer.beginTime = host.layer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
        await delivered.wait()
        if transition == .repeatingFade {
          // A repeating fade can be back in its transparent half by the time this resumes,
          // so check that delivery came after the first 0.3 s transparent half instead.
          #expect((deliveredLayerTime ?? 0) - pausedTime >= 0.3)
        } else {
          #expect((target.layer.presentation() ?? target.layer).opacity > 0)
        }
        #expect(events == [.impression(appID: "sample")])
      }

      @Test(arguments: [true, false])
      func hostScrollAndRepeatedCatalogCountOncePerSession(reparent: Bool) async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let host = UIScrollView(frame: window.bounds)
        host.contentSize = CGSize(width: 500, height: 1200)
        window.addSubview(host)
        window.isHidden = false
        defer { window.isHidden = true }
        let row = MoreAppsView(configuration: .init(showsTitle: false))
        row.frame = CGRect(x: 0, y: 600, width: 500, height: 500)
        let container = UIView(frame: CGRect(origin: .zero, size: host.contentSize))
        if reparent {
          window.addSubview(container)
        } else {
          host.addSubview(container)
        }
        container.addSubview(row)
        let apps = [TestFixtures.app(platforms: [.current])]
        let applied = AsyncTestSignal()
        let delivered = AsyncTestSignal()
        var offsets: [CGFloat] = []
        row.snapshotDidApply = { applied.signal() }
        row.onEvent = { [weak host] event in
          if case .impression = event, let host {
            offsets.append(host.contentOffset.y)
            delivered.signal()
          }
        }
        row.setApps(apps)
        await applied.wait()
        row.layoutIfNeeded()
        await row.waitForPendingImpressions()
        #expect(offsets.isEmpty)
        if reparent {
          host.addSubview(container)
          row.refreshImpressions()
          await row.waitForPendingImpressions()
        }
        host.contentOffset.y = 600
        await delivered.wait()
        host.contentOffset.y = 0
        await row.waitForPendingImpressions()
        host.contentOffset.y = 600
        await row.waitForPendingImpressions()
        #expect(offsets == [600])
        #expect(!row.isObservingImpressions)
        row.setApps(apps)
        await delivered.wait(forCount: 2)
        #expect(!row.isObservingImpressions)
        await row.load(using: StaticMoreAppsProvider(apps: apps))
        await delivered.wait(forCount: 3)
        await row.reload()
        await delivered.wait(forCount: 4)
        #expect(offsets == [600, 600, 600, 600])
      }
    #endif

    @Test
    func stoppingObservationCancelsRetryAndAllowsReconnection() {
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
      let host = UIScrollView(frame: window.bounds)
      let row = UIView(frame: host.bounds)
      window.addSubview(host)
      host.addSubview(row)
      window.isHidden = false
      defer { window.isHidden = true }
      let visibility = MoreAppsVisibility()
      var changes = 0
      visibility.observeHosts(of: row) { changes += 1 }
      visibility.recheckAfterLayerChange()
      #expect(visibility.hasPendingRecheck)
      visibility.stopObserving()
      #expect(!visibility.hasPendingRecheck)
      host.contentOffset.y = 10
      #expect(changes == 0)
      visibility.observeHosts(of: row) { changes += 1 }
      host.contentOffset.y = 20
      #expect(changes > 0)
    }

    #if os(iOS)
      @Test
      func increasingLimitResumesObservationOnlyForUnseenApps() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1600, height: 600))
        let host = UIView(frame: window.bounds)
        window.addSubview(host)
        window.isHidden = false
        defer { window.isHidden = true }
        let row = MoreAppsView(configuration: .init(showsTitle: false, maximumNumberOfItems: 1))
        row.frame = host.bounds
        host.addSubview(row)
        let delivered = AsyncTestSignal()
        let applied = AsyncTestSignal()
        var ids: [String] = []
        row.snapshotDidApply = { applied.signal() }
        row.onEvent = { event in
          guard case .impression(let id) = event else { return }
          ids.append(id)
          delivered.signal()
        }
        row.setApps([
          TestFixtures.app(id: "first", platforms: [.current]),
          TestFixtures.app(id: "second", bundleIdentifier: "com.example.second", platforms: [.current], sortOrder: 1),
        ])
        await applied.wait()
        row.layoutIfNeeded()
        await delivered.wait()
        host.isHidden = true
        row.update(configuration: .init(showsTitle: false))
        await applied.wait(forCount: 2)
        row.layoutIfNeeded()
        await row.waitForPendingImpressions()
        #expect(ids == ["first"])
        #expect(row.isObservingImpressions)
        host.isHidden = false
        await delivered.wait(forCount: 2)
        #expect(ids == ["first", "second"])
        #expect(!row.isObservingImpressions)
      }

      @Test
      func titleOnlyViewportDefersImpressionUntilCardAppears() async throws {
        let row = MoreAppsView(configuration: .init(title: "More\nApps\nAvailable"))
        row.frame = CGRect(x: 0, y: 0, width: 500, height: 40)
        let window = UIWindow(frame: row.bounds)
        window.addSubview(row)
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
        let viewport = try #require(row.subviews.compactMap { $0 as? UIScrollView }.first)
        let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
        let index = IndexPath(item: 0, section: 0)
        let cell = try #require(list.cellForItem(at: index))
        try #require(list.frame.minY >= viewport.bounds.maxY)
        row.collectionView(list, willDisplay: cell, forItemAt: index)
        await row.waitForPendingImpressions()
        #expect(events.isEmpty)
        let offset = CGPoint(x: 0, y: viewport.contentSize.height - viewport.bounds.height)
        viewport.setContentOffset(offset, animated: false)
        await delivered.wait()
        viewport.setContentOffset(.zero, animated: false)
        await row.waitForPendingImpressions()
        viewport.setContentOffset(offset, animated: false)
        await row.waitForPendingImpressions()
        #expect(events == [.impression(appID: "sample")])
      }

      @Test(arguments: [true, false])
      func fixedHeightKeepsLargeCardsAboveSibling(showsTitle: Bool) async throws {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 500, height: 400))
        let sibling = UIView(frame: CGRect(x: 0, y: 80, width: 500, height: 320))
        let row = MoreAppsView(configuration: .init(title: "Apps", showsTitle: showsTitle))
        host.addSubview(sibling)
        host.addSubview(row)
        row.frame = CGRect(x: 0, y: 0, width: 500, height: 80)
        row.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        let applied = AsyncTestSignal()
        row.snapshotDidApply = { applied.signal() }
        row.setApps([TestFixtures.app(platforms: [.current])])
        await applied.wait()
        row.layoutIfNeeded()
        let viewport = try #require(row.subviews.compactMap { $0 as? UIScrollView }.first)
        let list = try #require(row.viewportSubviews.compactMap { $0 as? UICollectionView }.first)
        let card = try #require(list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
        #expect(viewport.clipsToBounds && viewport.isScrollEnabled)
        #expect(viewport.convert(viewport.bounds, to: host).maxY <= sibling.frame.minY)
        #expect(list.convert(card.frame, to: host).maxY > sibling.frame.minY)
        let end = viewport.contentSize.height - viewport.bounds.height
        try #require(end > 0)
        viewport.setContentOffset(CGPoint(x: 0, y: end), animated: false)
        #expect(list.convert(card.frame, to: host).maxY <= sibling.frame.minY)
        #expect(host.hitTest(CGPoint(x: 50, y: 90), with: nil) === sibling)
      }
    #endif
  }
#endif
