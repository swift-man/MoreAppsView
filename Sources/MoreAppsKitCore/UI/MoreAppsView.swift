//
//  MoreAppsView.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 8/1/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import ComposableArchitecture
  import UIKit

  /// A reusable, horizontally scrolling UIKit view for cross-promoting apps.
  ///
  /// The view filters all input through the current platform and bundle identifier,
  /// renders changes with a diffable data source, and owns no view-controller state.
  @MainActor
  public final class MoreAppsView: UIView {
    static let titleSpacing: CGFloat = 8

    private enum Section {
      case main
    }

    /// Receives analytics-neutral interaction and loading events.
    ///
    /// MoreAppsKit does not collect, persist, or transmit these events itself.
    /// Up to the 100 most recent undelivered events are retained temporarily in
    /// memory and delivered when a handler becomes available.
    public var onEvent: ((MoreAppsEvent) -> Void)? {
      didSet { scheduleEventDeliveryIfNeeded() }
    }

    /// A host-owned full-screen view that displays the focused app's artwork.
    ///
    /// Place the background view behind the host interface before assigning it.
    /// MoreAppsView keeps only a weak reference and synchronizes tvOS Focus Engine
    /// changes with ``MoreApp/resolvedBackgroundImageURL(for:)``, using explicit
    /// destination artwork before registered default screenshots.
    /// Do not share one background view between multiple live MoreAppsView
    /// instances; ownership is exclusive and the most recent assignment wins.
    public weak var focusedBackgroundView: MoreAppsFocusedBackgroundView? {
      didSet {
        titleLabel.showsBackdrop = focusedBackgroundView != nil
        #if os(tvOS)
          titleTopConstraint.constant = titleLabel.showsBackdrop ? MoreAppsTitleLabel.backdropVerticalPadding : 0
        #endif
        guard oldValue !== focusedBackgroundView else { return }
        oldValue?.detach(ownerID: focusedBackgroundOwnerID)
        focusedBackgroundView?.attach(ownerID: focusedBackgroundOwnerID) {
          [weak self, weak background = focusedBackgroundView] in
          guard let self, self.focusedBackgroundView === background else { return }
          self.focusedBackgroundView = nil
        }
        renderFocusedBackground(
          appID: store.focusedAppID,
          imageURL: store.focusedBackgroundImageURL,
          dataSessionID: store.dataSessionID
        )
      }
    }

    private var configuration: MoreAppsConfiguration
    private var imageLoader: any MoreAppsImageLoading
    private let flowLayout: UICollectionViewFlowLayout
    private let viewport = UIScrollView()
    private lazy var impressions = MoreAppsImpressionTracker(
      row: self, collectionView: collectionView, store: store
    ) { [weak self] in self?.dataSource?.itemIdentifier(for: $0) }
    private var renderedSessionID: Int?
    private let collectionView: UICollectionView
    private let titleLabel = MoreAppsTitleLabel()
    private let store: StoreOf<MoreAppsFeature>
    private let focusedBackgroundOwnerID = UUID()
    private var dataSource: UICollectionViewDiffableDataSource<Section, MoreApp.ID>!
    private var provider: MoreAppsProviderClient?
    private var currentApps: [MoreApp.ID: MoreApp] = [:]
    private var currentOrderedApps: [MoreApp] = []
    private var hasAppliedSnapshot = false
    var snapshotDidApply: (() -> Void)?
    private var eventDeliveryTask: Task<Void, Never>?
    private var collectionHeightConstraint: NSLayoutConstraint!
    private var titleLeadingConstraint: NSLayoutConstraint!
    private var titleTrailingConstraint: NSLayoutConstraint!
    private var titleTopConstraint: NSLayoutConstraint!
    private var collectionTopToTitleConstraint: NSLayoutConstraint!
    private var collectionTopConstraint: NSLayoutConstraint!

    /// Creates a More Apps view with explicit testable collaborators.
    ///
    /// - Parameters:
    ///   - configuration: Visual and behavioral options for the view.
    ///   - opener: The object used for deep links and App Store URLs.
    ///   - imageLoader: The loader used for remote app icons.
    public convenience init(
      configuration: MoreAppsConfiguration,
      opener: any MoreAppsOpening,
      imageLoader: any MoreAppsImageLoading
    ) {
      self.init(
        configuration: configuration,
        opener: opener,
        presenter: nil,
        imageLoader: imageLoader
      )
    }

    /// Creates a More Apps view with explicit testable collaborators.
    ///
    /// - Parameters:
    ///   - configuration: Visual and behavioral options for the view.
    ///   - opener: The object used for deep links and App Store URLs.
    ///   - presenter: An optional platform presentation implementation. In
    ///     platform-presentation mode, iOS falls back to `opener` when it is
    ///     absent or fails. tvOS bypasses this collaborator and opens its
    ///     destination immediately.
    ///   - imageLoader: The loader used for remote app icons.
    public init(
      configuration: MoreAppsConfiguration,
      opener: any MoreAppsOpening,
      presenter: (any MoreAppsPresenting)?,
      imageLoader: any MoreAppsImageLoading
    ) {
      self.configuration = configuration
      self.imageLoader = imageLoader

      let flowLayout = UICollectionViewFlowLayout()
      flowLayout.scrollDirection = .horizontal
      flowLayout.minimumInteritemSpacing = configuration.cardSpacing
      flowLayout.minimumLineSpacing = configuration.cardSpacing
      self.flowLayout = flowLayout
      self.collectionView = UICollectionView(
        frame: .zero,
        collectionViewLayout: flowLayout
      )

      let store = Store(
        initialState: MoreAppsFeature.State(
          maximumNumberOfItems: configuration.maximumNumberOfItems,
          allowedCustomDeepLinkSchemes: configuration
            .allowedCustomDeepLinkSchemes,
          selectionBehavior: configuration.selectionBehavior
        )
      ) {
        MoreAppsFeature()
      } withDependencies: {
        $0.moreAppsEnvironment = .live
        $0.moreAppsOpen = MoreAppsOpenClient(opener: opener)
        $0.moreAppsPresentation = MoreAppsPresentationClient(
          presenter: presenter
        )
      }
      self.store = store

      super.init(frame: .zero)

      setUpViews()
      configureDataSource()
      bindStore()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("MoreAppsView supports programmatic initialization only.")
    }

    deinit {
      let backgroundView = focusedBackgroundView
      let ownerID = focusedBackgroundOwnerID
      Task { @MainActor [weak backgroundView, ownerID] in
        backgroundView?.detach(ownerID: ownerID)
      }
      eventDeliveryTask?.cancel()
    }

    /// Replaces the current catalog with app metadata supplied directly in code.
    ///
    /// This begins a new impression session and cancels an in-progress provider load.
    ///
    /// - Parameter apps: The unfiltered app catalog.
    public func setApps(_ apps: [MoreApp]) {
      provider = nil
      store.send(.setApps(apps))
      updateVisibility(isEmpty: store.apps.isEmpty)
    }

    /// Loads and displays an app catalog from a provider.
    ///
    /// A subsequent call to ``reload()`` uses the same provider. Starting another
    /// load cancels the prior load effect.
    ///
    /// - Parameter provider: The catalog source to fetch.
    public func load(using provider: any MoreAppsProviding) async {
      let client = MoreAppsProviderClient(provider)
      self.provider = client
      await store.send(.load(client)).finish()
    }

    /// Reloads the most recently supplied provider.
    ///
    /// This method does nothing until ``load(using:)`` has supplied a provider.
    public func reload() async {
      guard let provider else { return }
      await store.send(.load(provider)).finish()
    }

    /// Requests a visibility check after adding, replacing, or removing a Core Animation
    /// effect directly on a host layer without changing a UIKit property.
    /// Call once per change, not every frame: this restarts animation sampling.
    /// This does not start a new data session or repeat recorded impressions.
    public func refreshImpressions() {
      impressions.refresh()
    }

    func update(imageLoader newImageLoader: any MoreAppsImageLoading) {
      guard imageLoader !== newImageLoader else { return }
      imageLoader = newImageLoader
      reconfigureCurrentItems()
    }

    func update(configuration newConfiguration: MoreAppsConfiguration) {
      guard configuration != newConfiguration else {
        return
      }

      let previousMaximum = configuration.maximumNumberOfItems
      let previousAllowedSchemes = configuration.allowedCustomDeepLinkSchemes
      let previousSelectionBehavior = configuration.selectionBehavior
      configuration = newConfiguration

      titleLabel.text =
        configuration.title
        ?? String(
          localized: "more_apps_title",
          bundle: .module
        )
      titleLabel.isHidden = !configuration.showsTitle
      titleLeadingConstraint.constant = configuration.contentInsets.leading
      titleTrailingConstraint.constant = -configuration.contentInsets.trailing
      updateTitleLayoutConstraints()
      flowLayout.minimumInteritemSpacing = configuration.cardSpacing
      flowLayout.minimumLineSpacing = configuration.cardSpacing

      if previousMaximum != configuration.maximumNumberOfItems {
        store.send(
          .setMaximumNumberOfItems(configuration.maximumNumberOfItems)
        )
      }

      updateVisibility(isEmpty: store.apps.isEmpty)

      if previousAllowedSchemes != configuration.allowedCustomDeepLinkSchemes {
        store.send(
          .setAllowedCustomDeepLinkSchemes(
            configuration.allowedCustomDeepLinkSchemes
          )
        )
      }

      if previousSelectionBehavior != configuration.selectionBehavior {
        store.send(
          .setSelectionBehavior(configuration.selectionBehavior)
        )
      }

      reconfigureCurrentItems()
      setNeedsLayout()
    }

    /// Updates platform-specific card metrics after the view's bounds change.
    public override func layoutSubviews() {
      super.layoutSubviews()
      updateLayoutMetrics()
      impressions.schedule()
    }

    /// Refreshes host scroll observations when this row enters or leaves a window.
    public override func didMoveToWindow() {
      super.didMoveToWindow()
      impressions.hostChanged()
    }

    /// Reconnects scroll observations when moving between hosts in the same window.
    public override func didMoveToSuperview() {
      super.didMoveToSuperview()
      impressions.hostChanged()
    }

    private func setUpViews() {
      clipsToBounds = true
      isHidden = configuration.hidesWhenEmpty

      viewport.translatesAutoresizingMaskIntoConstraints = false
      viewport.contentInsetAdjustmentBehavior = .never
      viewport.delegate = self
      #if os(iOS)
        viewport.scrollsToTop = false
      #endif
      addSubview(viewport)
      let content = viewport.contentLayoutGuide
      let frameGuide = viewport.frameLayoutGuide

      titleLabel.translatesAutoresizingMaskIntoConstraints = false
      titleLabel.font = .preferredFont(forTextStyle: .title3)
      titleLabel.adjustsFontForContentSizeCategory = true
      titleLabel.textColor = .label
      titleLabel.numberOfLines = 0
      titleLabel.text =
        configuration.title
        ?? String(
          localized: "more_apps_title",
          bundle: .module
        )
      titleLabel.isHidden = !configuration.showsTitle
      viewport.addSubview(titleLabel)

      collectionView.translatesAutoresizingMaskIntoConstraints = false
      collectionView.backgroundColor = .clear
      collectionView.showsHorizontalScrollIndicator = false
      collectionView.alwaysBounceHorizontal = true
      collectionView.clipsToBounds = true
      collectionView.contentInsetAdjustmentBehavior = .never
      collectionView.delegate = self
      collectionView.register(
        MoreAppCardCell.self,
        forCellWithReuseIdentifier: MoreAppCardCell.reuseIdentifier
      )
      #if os(tvOS)
        collectionView.remembersLastFocusedIndexPath = true
      #endif
      viewport.addSubview(collectionView)

      let collectionHeightConstraint = collectionView.heightAnchor.constraint(
        equalToConstant: 128
      )
      self.collectionHeightConstraint = collectionHeightConstraint

      titleLeadingConstraint = titleLabel.leadingAnchor.constraint(
        equalTo: content.leadingAnchor,
        constant: configuration.contentInsets.leading
      )
      titleTrailingConstraint = titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: content.trailingAnchor,
        constant: -configuration.contentInsets.trailing
      )
      titleTopConstraint = titleLabel.topAnchor.constraint(equalTo: content.topAnchor)
      collectionTopToTitleConstraint = collectionView.topAnchor.constraint(
        equalTo: titleLabel.bottomAnchor,
        constant: Self.titleSpacing
      )
      collectionTopConstraint = collectionView.topAnchor.constraint(
        equalTo: content.topAnchor
      )

      // Preserve the row beside ordinary labels, but allow required host heights.
      let noStretch = frameGuide.heightAnchor.constraint(lessThanOrEqualTo: content.heightAnchor)
      noStretch.priority = .defaultLow + 2
      let resistCompression = frameGuide.heightAnchor.constraint(greaterThanOrEqualTo: content.heightAnchor)
      resistCompression.priority = .defaultHigh + 1
      titleLabel.setContentHuggingPriority(.defaultLow + 3, for: .vertical)
      titleLabel.setContentCompressionResistancePriority(.defaultHigh + 2, for: .vertical)
      let constraints: [NSLayoutConstraint] = [
        viewport.topAnchor.constraint(equalTo: topAnchor),
        viewport.bottomAnchor.constraint(equalTo: bottomAnchor),
        viewport.leadingAnchor.constraint(equalTo: leadingAnchor),
        viewport.trailingAnchor.constraint(equalTo: trailingAnchor),
        content.widthAnchor.constraint(equalTo: frameGuide.widthAnchor),
        noStretch,
        resistCompression,
        titleLeadingConstraint,
        titleTrailingConstraint,
        collectionView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        collectionView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        collectionView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        collectionHeightConstraint,
      ]
      NSLayoutConstraint.activate(constraints)
      updateTitleLayoutConstraints()

      registerForTraitChanges([
        UITraitHorizontalSizeClass.self,
        UITraitPreferredContentSizeCategory.self,
      ]) { (view: MoreAppsView, _) in
        view.setNeedsLayout()
      }
    }

    private func configureDataSource() {
      dataSource = UICollectionViewDiffableDataSource<Section, MoreApp.ID>(
        collectionView: collectionView
      ) { [weak self] collectionView, indexPath, appID in
        guard let self,
          let app = self.currentApps[appID],
          let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MoreAppCardCell.reuseIdentifier,
            for: indexPath
          ) as? MoreAppCardCell
        else {
          return nil
        }

        cell.configure(
          with: app,
          configuration: self.configuration,
          imageLoader: self.imageLoader
        )
        return cell
      }
    }

    private func bindStore() {
      observe { [weak self] in
        guard let self else { return }
        self.render(
          apps: self.store.apps,
          focusedAppID: self.store.focusedAppID,
          focusedBackgroundImageURL: self.store.focusedBackgroundImageURL,
          dataSessionID: self.store.dataSessionID
        )
      }
    }

    private func updateVisibility(isEmpty: Bool) {
      let hidden = configuration.hidesWhenEmpty && isEmpty
      guard hidden != isHidden else { return }
      isHidden = hidden
      invalidateIntrinsicContentSize()
    }

    private func render(
      apps: [MoreApp],
      focusedAppID: MoreApp.ID?,
      focusedBackgroundImageURL: URL?,
      dataSessionID: Int
    ) {
      updateVisibility(isEmpty: apps.isEmpty)

      let newSession = renderedSessionID != dataSessionID
      let changed = apps != currentOrderedApps
      renderedSessionID = dataSessionID
      if changed || newSession {
        impressions.update(apps: apps, sessionID: dataSessionID)
      }
      if changed { applySnapshot(apps: apps) }
      renderFocusedBackground(
        appID: focusedAppID,
        imageURL: focusedBackgroundImageURL,
        dataSessionID: dataSessionID
      )

      // Keep this observation active so reducer-enqueued events schedule delivery.
      _ = store.pendingEvents
      scheduleEventDeliveryIfNeeded()
    }

    private func applySnapshot(apps: [MoreApp]) {
      let previousApps = currentApps
      currentOrderedApps = apps
      currentApps = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })

      var snapshot = NSDiffableDataSourceSnapshot<Section, MoreApp.ID>()
      snapshot.appendSections([.main])
      snapshot.appendItems(apps.map(\.id), toSection: .main)

      let changedIDs = apps.compactMap { app -> MoreApp.ID? in
        guard let previous = previousApps[app.id], previous != app else {
          return nil
        }
        return app.id
      }
      snapshot.reconfigureItems(changedIDs)

      dataSource.apply(
        snapshot,
        animatingDifferences: hasAppliedSnapshot
      ) { [weak self] in
        self?.impressions.schedule()
        self?.snapshotDidApply?()
      }
      hasAppliedSnapshot = true
    }

    private func reconfigureCurrentItems() {
      guard hasAppliedSnapshot else { return }

      var snapshot = dataSource.snapshot()
      snapshot.reconfigureItems(snapshot.itemIdentifiers)
      dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func renderFocusedBackground(
      appID: MoreApp.ID?,
      imageURL: URL?,
      dataSessionID: Int
    ) {
      focusedBackgroundView?.display(
        appID: appID,
        imageURL: imageURL,
        requestRevision: dataSessionID,
        ownerID: focusedBackgroundOwnerID
      )
    }

    #if os(tvOS)
      func updateFocusedApp(at indexPath: IndexPath?) {
        let appID: MoreApp.ID? = indexPath.flatMap {
          dataSource.itemIdentifier(for: $0)
        }
        store.send(.focusChanged(appID: appID))
      }
    #endif

    private func scheduleEventDeliveryIfNeeded() {
      guard eventDeliveryTask == nil,
        onEvent != nil,
        !store.pendingEvents.isEmpty
      else {
        return
      }

      eventDeliveryTask = Task { [weak self] in
        await Task.yield()

        while !Task.isCancelled {
          let deliveredEvent: Bool
          do {
            guard let self else { return }
            deliveredEvent = self.deliverNextPendingEvent()
          }
          guard deliveredEvent else { break }
          await Task.yield()
        }

        guard let self else { return }
        self.eventDeliveryTask = nil
        if !self.store.pendingEvents.isEmpty {
          self.scheduleEventDeliveryIfNeeded()
        }
      }
    }

    private func deliverNextPendingEvent() -> Bool {
      guard let envelope = store.pendingEvents.first,
        let onEvent
      else {
        return false
      }

      onEvent(envelope.event)
      store.send(.eventDelivered(envelope.id))
      return true
    }

    private func updateTitleLayoutConstraints() {
      if configuration.showsTitle {
        NSLayoutConstraint.deactivate([collectionTopConstraint])
        NSLayoutConstraint.activate([
          titleTopConstraint,
          collectionTopToTitleConstraint,
        ])
      } else {
        NSLayoutConstraint.deactivate([
          titleTopConstraint,
          collectionTopToTitleConstraint,
        ])
        NSLayoutConstraint.activate([collectionTopConstraint])
      }
    }

    private func updateLayoutMetrics() {
      let row = rowMetrics(for: bounds.width)
      collectionHeightConstraint.constant = row.height
      collectionTopToTitleConstraint.constant = row.spacing
      guard let cardSize = row.cardSize else {
        collectionView.isHidden = true
        return
      }
      let focusPadding = MoreAppsCardMetrics.focusPadding(for: cardSize.height)
      let direction = effectiveUserInterfaceLayoutDirection
      let left =
        direction == .rightToLeft
        ? configuration.contentInsets.trailing
        : configuration.contentInsets.leading
      let right =
        direction == .rightToLeft
        ? configuration.contentInsets.leading
        : configuration.contentInsets.trailing

      flowLayout.itemSize = cardSize
      flowLayout.sectionInset = UIEdgeInsets(
        top: configuration.contentInsets.top + focusPadding,
        left: left,
        bottom: configuration.contentInsets.bottom + focusPadding,
        right: right
      )
      collectionView.isHidden = false
    }

    private func rowMetrics(for width: CGFloat) -> (cardSize: CGSize?, height: CGFloat, spacing: CGFloat) {
      let insets = configuration.contentInsets
      let available = width - insets.leading - insets.trailing
      guard available >= MoreAppsCardMetrics.minimumWidth else { return (nil, 0, 0) }
      let card = MoreAppsCardMetrics(
        traits: traitCollection, availableWidth: available, showsSubtitle: configuration.showsSubtitle
      ).size
      let height = card.height + insets.top + insets.bottom + 2 * MoreAppsCardMetrics.focusPadding(for: card.height)
      return (card, height, Self.titleSpacing)
    }

    /// Supplies row metrics for a required width while UIKit evaluates the
    /// host's constraints and fitting priorities.
    /// This applies to direct measurements only. When measuring a parent,
    /// lay out the row at its new width first to update its height constraints.
    public override func systemLayoutSizeFitting(
      _ targetSize: CGSize,
      withHorizontalFittingPriority horizontal: UILayoutPriority,
      verticalFittingPriority vertical: UILayoutPriority
    ) -> CGSize {
      guard horizontal == .required, vertical != .required,
        targetSize.width.isFinite, targetSize.width > 0,
        targetSize.width != UIView.layoutFittingExpandedSize.width
      else {
        return super.systemLayoutSizeFitting(
          targetSize, withHorizontalFittingPriority: horizontal, verticalFittingPriority: vertical)
      }
      let row = rowMetrics(for: targetSize.width)
      let previousHeight = collectionHeightConstraint.constant
      let previousSpacing = collectionTopToTitleConstraint.constant
      guard row.height != previousHeight || row.spacing != previousSpacing else {
        return super.systemLayoutSizeFitting(
          targetSize, withHorizontalFittingPriority: horizontal, verticalFittingPriority: vertical)
      }
      defer {
        collectionHeightConstraint.constant = previousHeight
        collectionTopToTitleConstraint.constant = previousSpacing
      }
      collectionHeightConstraint.constant = row.height
      collectionTopToTitleConstraint.constant = row.spacing
      return super.systemLayoutSizeFitting(
        targetSize, withHorizontalFittingPriority: horizontal, verticalFittingPriority: vertical)
    }
  }

  extension MoreAppsView: UICollectionViewDelegate {
    #if os(tvOS)
      /// Synchronizes Focus Engine changes with optional background artwork.
      public func collectionView(
        _ collectionView: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with coordinator: UIFocusAnimationCoordinator
      ) {
        updateFocusedApp(at: context.nextFocusedIndexPath)
        if let indexPath = context.nextFocusedIndexPath {
          revealFocusedCard(at: indexPath, animated: !UIAccessibility.isReduceMotionEnabled)
        }
      }

      func revealFocusedCard(at indexPath: IndexPath, animated: Bool) {
        guard let item = collectionView.layoutAttributesForItem(at: indexPath) else { return }
        let insets = flowLayout.sectionInset
        let margin = min(insets.left, insets.right)
        let target = item.frame.insetBy(dx: -margin, dy: 0)
        guard !collectionView.bounds.contains(target) else { return }
        collectionView.scrollRectToVisible(target, animated: animated)
      }
    #endif

    /// Handles selection of a promoted app card.
    public func collectionView(
      _ collectionView: UICollectionView,
      didSelectItemAt indexPath: IndexPath
    ) {
      guard let appID = dataSource.itemIdentifier(for: indexPath) else {
        return
      }
      store.send(.selected(appID: appID))
    }

    /// Rechecks cards when either scroll view reveals new content.
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
      impressions.viewportChanged()
    }

    var isObservingImpressions: Bool { impressions.isObserving }

    // Tests await both stages before asserting that no impression was delivered.
    func waitForPendingImpressions() async {
      await impressions.waitForCheck()
      scheduleEventDeliveryIfNeeded()
      await eventDeliveryTask?.value
    }

    /// Records the first visible impression for an app in the current data session.
    public func collectionView(
      _ collectionView: UICollectionView,
      willDisplay cell: UICollectionViewCell,
      forItemAt indexPath: IndexPath
    ) {
      impressions.schedule()
    }
  }
#endif
