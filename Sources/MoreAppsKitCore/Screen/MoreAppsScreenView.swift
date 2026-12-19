//
//  MoreAppsScreenView.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import ComposableArchitecture
import UIKit

/// A vertically scrolling catalog with independent category rows and automatic loading.
@MainActor
public final class MoreAppsScreenView: UIView, UIScrollViewDelegate {
  private let store: StoreOf<MoreAppsFeature>
  private let loader: any MoreAppsImageLoading
  private let configuration: MoreAppsConfiguration
  private let provider: MoreAppsProviderClient
  private let viewport = UIScrollView()
  // Keep title backdrop constraints off the scroll view's content layout guide.
  private let content = UIView()
  private let background: MoreAppsFocusedBackgroundView
  private let status = MoreAppsScreenStatus()
  private let heading = MoreAppsTitleLabel()
  private var shelves: [MoreAppsShelf] = []
  private var trackedRows = Set<Int>()
  private var labels: [MoreAppsTitleLabel] = []
  private var session = 0
  private var pendingID: String?
  private var started = false
  private var needsInitialFocus = false
  private weak var activeShelf: MoreAppsShelf?
  private var delivery: Task<Void, Never>?

  /// Receives selection, impression and provider events for all rows.
  public var onEvent: ((MoreAppsEvent) -> Void)? {
    didSet { scheduleDelivery() }
  }

  /// Creates a screen with an injectable catalog, image loader and URL opener.
  /// The initial ID is resolved once, after platform and host filtering.
  public init(
    provider: any MoreAppsProviding, focusedAppID: String? = nil,
    configuration: MoreAppsConfiguration, imageLoader: any MoreAppsImageLoading, opener: any MoreAppsOpening
  ) {
    self.provider = MoreAppsProviderClient(provider)
    pendingID = focusedAppID
    self.configuration = configuration
    loader = imageLoader
    background = MoreAppsFocusedBackgroundView(imageLoader: imageLoader)
    let presenter = DefaultMoreAppsPresenter()
    store = Store(
      initialState: MoreAppsFeature.State(
        maximumNumberOfItems: configuration.maximumNumberOfItems,
        allowedCustomDeepLinkSchemes: configuration.allowedCustomDeepLinkSchemes,
        selectionBehavior: configuration.selectionBehavior
      )
    ) {
      MoreAppsFeature()
    } withDependencies: {
      $0.moreAppsEnvironment = .live
      $0.moreAppsOpen = MoreAppsOpenClient(opener: opener)
      $0.moreAppsPresentation = MoreAppsPresentationClient(presenter: presenter)
    }
    super.init(frame: .zero)
    presenter.presentingView = self
    #if os(tvOS)
      backgroundColor = .black
      addSubview(background)
    #else
      backgroundColor = .systemBackground
    #endif
    addSubview(viewport)
    viewport.addSubview(content)
    viewport.delegate = self
    viewport.contentInsetAdjustmentBehavior = .never
    heading.text = configuration.title ?? String(localized: "more_apps_title", bundle: .module)
    heading.isHidden = !configuration.showsTitle
    #if os(tvOS)
      addHeading(heading, style: .title1)
    #else
      addHeading(heading, style: .largeTitle)
    #endif
    addSubview(status)
    status.retry.addAction(UIAction { [weak self] _ in self?.load() }, for: .primaryActionTriggered)
    registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitHorizontalSizeClass.self]) {
      (view: MoreAppsScreenView, _) in view.setNeedsLayout()
    }
    observe { [weak self] in self?.render() }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  /// Loads once on first attachment, retaining scroll positions on return.
  public override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else { return }
    if !started { load() }
    setNeedsLayout()
  }

  private func load() {
    started = true
    store.send(.load(provider))
  }

  private func scheduleDelivery() {
    guard !store.pendingEvents.isEmpty, onEvent != nil, delivery == nil else { return }
    delivery = Task { [weak self] in
      while self?.deliverNextEvent() == true {
        await Task.yield()
      }
      self?.delivery = nil
    }
  }

  private func deliverNextEvent() -> Bool {
    guard let handler = onEvent, let next = store.pendingEvents.first else { return false }
    store.send(.eventDelivered(next.id))
    handler(next.event)
    return true
  }

  private func render() {
    scheduleDelivery()
    let loading = store.isLoading
    let previouslyHidden = viewport.isHidden
    let retryHidden = status.retry.isHidden
    if session != store.dataSessionID {
      session = store.dataSessionID
      buildRows(MoreAppsSection.grouped(store.apps))
    }
    status.update(loading: loading || !started, empty: !store.lastLoadFailed)
    status.isHidden = !shelves.isEmpty
    viewport.isHidden = shelves.isEmpty
    #if os(tvOS)
      if !loading && (previouslyHidden != viewport.isHidden || retryHidden != status.retry.isHidden) {
        needsInitialFocus = true
        setNeedsLayout()
      }
      background.display(
        appID: store.focusedAppID, imageURL: store.focusedBackgroundImageURL,
        requestRevision: session)
    #endif
  }

  private func addHeading(_ label: MoreAppsTitleLabel, style: UIFont.TextStyle) {
    label.font = .preferredFont(forTextStyle: style)
    label.numberOfLines = 2
    label.adjustsFontForContentSizeCategory = true
    label.accessibilityTraits.insert(.header)
    #if os(tvOS)
      label.showsBackdrop = true
    #endif
    content.addSubview(label)
  }

  private func buildRows(_ sections: [MoreAppsSection]) {
    trackedRows.removeAll()
    shelves.forEach { $0.removeFromSuperview() }
    labels.forEach { $0.removeFromSuperview() }
    labels.removeAll()
    shelves = sections.enumerated().map { index, section in
      let label = MoreAppsTitleLabel()
      label.text = section.title
      label.isHidden = section.title == nil
      addHeading(label, style: .title2)
      labels.append(label)
      let shelf = MoreAppsShelf(section: section, store: store, configuration: configuration, loader: loader)
      shelf.onDrag = { [weak self] in self?.activeShelf?.clearEmphasis() }
      shelf.onFocus = { [weak self, weak shelf] id in
        guard let self, let shelf else { return }
        self.activeShelf = shelf
        self.pendingID = nil
        self.store.send(.focusChanged(appID: id))
        #if os(tvOS)
          self.revealRow(index, animated: !UIAccessibility.isReduceMotionEnabled)
        #else
          self.shelves.forEach { $0.clearEmphasis() }
        #endif
      }
      content.addSubview(shelf)
      return shelf
    }
    if let id = pendingID {
      activeShelf = shelves.first { $0.containsApp(id) }
      activeShelf?.preferredID = id
      if activeShelf == nil { pendingID = nil }
    }
    setNeedsLayout()
  }

  /// Prefers the last focused row when returning from another app.
  public override var preferredFocusEnvironments: [any UIFocusEnvironment] {
    if !status.isHidden && !status.retry.isHidden { return [status.retry] }
    if let preferred = activeShelf ?? shelves.first { return [preferred] }
    return super.preferredFocusEnvironments
  }

  /// Measures each category using the same card metrics as the embedded banner.
  public override func layoutSubviews() {
    super.layoutSubviews()
    background.frame = bounds
    let safe = safeAreaLayoutGuide.layoutFrame
    status.frame = safe
    viewport.frame = safe
    let width = safe.width
    guard width > 0, safe.height > 0 else { return }
    var y: CGFloat = 16
    func place(_ label: UILabel) {
      guard !label.isHidden else { return }
      let inset = configuration.contentInsets
      let available = max(1, width - inset.leading - inset.trailing)
      let size = label.sizeThatFits(CGSize(width: available, height: .greatestFiniteMagnitude))
      let x = effectiveUserInterfaceLayoutDirection == .rightToLeft ? width - inset.leading - size.width : inset.leading
      label.frame = CGRect(x: x, y: y, width: size.width, height: ceil(size.height))
      y = label.frame.maxY + 12
    }
    place(heading)
    for (index, shelf) in shelves.enumerated() {
      place(labels[index])
      let height = shelf.measure(width: width, traits: traitCollection)
      shelf.frame = CGRect(x: 0, y: y, width: width, height: height)
      y += height + 20
    }
    content.frame = CGRect(x: 0, y: 0, width: width, height: y)
    viewport.contentSize = content.bounds.size
    defer {
      updateVisibleRows()
      #if os(tvOS)
        if needsInitialFocus && window != nil {
          needsInitialFocus = false
          setNeedsFocusUpdate()
          updateFocusIfNeeded()
        }
      #endif
    }
    guard window != nil, let id = pendingID, let shelf = activeShelf, let index = shelves.firstIndex(of: shelf) else {
      return
    }
    pendingID = nil
    revealRow(index, animated: false)
    shelf.reveal(id)
  }

  private func revealRow(_ index: Int, animated: Bool) {
    let shelf = shelves[index]
    let label = labels[index]
    var rect = shelf.frame
    if !label.isHidden && rect.maxY - label.frame.minY <= viewport.bounds.height {
      rect = rect.union(label.frame)
    }
    if index == 0 && rect.maxY <= viewport.bounds.height {
      rect = CGRect(x: 0, y: 0, width: viewport.bounds.width, height: rect.maxY)
    }
    viewport.scrollRectToVisible(rect, animated: animated)
  }

  /// Only rows intersecting the vertical viewport need host visibility observers.
  public func scrollViewDidScroll(_ scrollView: UIScrollView) {
    updateVisibleRows()
  }

  private func updateVisibleRows() {
    let rect = viewport.bounds
    var lower = 0
    var upper = shelves.count
    while lower < upper {
      let mid = (lower + upper) / 2
      if shelves[mid].frame.maxY <= rect.minY { lower = mid + 1 } else { upper = mid }
    }
    var visible = Set<Int>()
    while lower < shelves.count, shelves[lower].frame.minY < rect.maxY {
      visible.insert(lower)
      lower += 1
    }
    for i in trackedRows.subtracting(visible) { shelves[i].trackViewport(false) }
    for i in visible.subtracting(trackedRows) { shelves[i].trackViewport(true) }
    trackedRows = visible
  }

  /// Clears the initial iOS accent when the user starts exploring other rows.
  public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    shelves.forEach { $0.clearEmphasis() }
  }
}
