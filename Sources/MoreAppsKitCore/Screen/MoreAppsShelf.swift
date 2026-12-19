//
//  MoreAppsShelf.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import ComposableArchitecture
import UIKit

/// One independent horizontal viewport. Every shelf shares the screen's store.
@MainActor
final class MoreAppsShelf: UICollectionView, UICollectionViewDelegate {
  private let flow = UICollectionViewFlowLayout()
  private let store: StoreOf<MoreAppsFeature>
  private var source: UICollectionViewDiffableDataSource<Int, String>!
  private var tracker: MoreAppsImpressionTracker?
  private let appsInRow: [MoreApp]
  var tracksViewport: Bool { tracker != nil }
  private let configuration: MoreAppsConfiguration
  private var emphasizedID: String?
  private var measured: (width: CGFloat, traits: UITraitCollection, size: CGSize)?
  var onFocus: ((String) -> Void)?
  var onDrag: (() -> Void)?
  var preferredID: String?

  init(
    section: MoreAppsSection, store: StoreOf<MoreAppsFeature>,
    configuration: MoreAppsConfiguration, loader: any MoreAppsImageLoading
  ) {
    self.store = store
    appsInRow = section.apps
    self.configuration = configuration
    flow.scrollDirection = .horizontal
    flow.minimumLineSpacing = configuration.cardSpacing
    super.init(frame: .zero, collectionViewLayout: flow)
    backgroundColor = .clear
    showsHorizontalScrollIndicator = false
    delegate = self
    register(MoreAppCardCell.self, forCellWithReuseIdentifier: MoreAppCardCell.reuseIdentifier)
    let apps = Dictionary(uniqueKeysWithValues: section.apps.map { ($0.id, $0) })
    source = UICollectionViewDiffableDataSource<Int, String>(collectionView: self) { [weak self] view, path, id in
      guard let app = apps[id],
        let cell = view.dequeueReusableCell(
          withReuseIdentifier: MoreAppCardCell.reuseIdentifier,
          for: path) as? MoreAppCardCell
      else { return nil }
      cell.configure(with: app, configuration: configuration, imageLoader: loader, catalog: true)
      self?.decorate(cell, id: id)
      return cell
    }
    var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
    snapshot.appendSections([0])
    snapshot.appendItems(section.apps.map(\.id))
    source.applySnapshotUsingReloadData(snapshot)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    tracker?.hostChanged()
  }

  func trackViewport(_ enabled: Bool) {
    guard enabled != tracksViewport else { return }
    guard enabled else {
      tracker?.stop()
      tracker = nil
      return
    }
    tracker = MoreAppsImpressionTracker(row: self, collectionView: self, store: store) {
      [weak self] in self?.source.itemIdentifier(for: $0)
    }
    tracker?.update(apps: appsInRow, sessionID: store.dataSessionID)
  }

  func measure(width: CGFloat, traits: UITraitCollection) -> CGFloat {
    let inset = configuration.contentInsets
    if measured?.width != width || measured?.traits != traits {
      measured = (width, traits, cardSize(width: width, traits: traits))
    }
    guard let size = measured?.size else { return 0 }
    let padding = MoreAppsCardMetrics.focusPadding(for: size.height)
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    let edges = UIEdgeInsets(
      top: padding + inset.top, left: rtl ? inset.trailing : inset.leading,
      bottom: padding + inset.bottom, right: rtl ? inset.leading : inset.trailing)
    if flow.itemSize != size { flow.itemSize = size }
    if flow.sectionInset != edges { flow.sectionInset = edges }
    return size.height + edges.top + edges.bottom
  }

  private func cardSize(width: CGFloat, traits: UITraitCollection) -> CGSize {
    let inset = configuration.contentInsets
    let available = max(1, width - inset.leading - inset.trailing)
    #if os(iOS)
      let peek = width - inset.leading - configuration.cardSpacing - 28
      let limit: CGFloat = traits.horizontalSizeClass == .regular ? 380 : 340
      let single = min(available, 480)
      let card = appsInRow.count == 1 ? single : min(available, max(1, peek), limit)
    #else
      let card = min(available, MoreAppsCardMetrics.maximumWidth)
    #endif
    let stacked = MoreAppsCardMetrics.stacksContent(width: card, traits: traits)
    let icon = MoreAppsCardMetrics.iconSize
    let padding = 2 * MoreAppsCardMetrics.contentInset
    let reserve = icon + MoreAppsCardMetrics.iconSpacing
    let textWidth = max(1, card - padding - (stacked ? 0 : reserve))
    let constraint = CGSize(width: textWidth, height: CGFloat.greatestFiniteMagnitude)
    let label = UILabel()
    func height(_ text: String, _ style: UIFont.TextStyle, lines: Int) -> CGFloat {
      label.font = .preferredFont(forTextStyle: style, compatibleWith: traits)
      label.numberOfLines = lines
      label.lineBreakMode = lines == 0 ? .byWordWrapping : .byTruncatingTail
      label.text = text
      return ceil(label.sizeThatFits(constraint).height)
    }
    var tallest: CGFloat = 0
    for app in appsInRow {
      var text = height(app.name, .headline, lines: stacked ? 4 : 2)
      if configuration.showsSubtitle, let subtitle = app.subtitle, !subtitle.isEmpty {
        text += height(subtitle, .subheadline, lines: stacked ? 3 : 2) + MoreAppsCardMetrics.textSpacing
      }
      let caption = MoreAppCardCell.caption(for: app, configuration: configuration)
      text += height(caption.action, .footnote, lines: 0) + MoreAppsCardMetrics.subtitleToActionSpacing
      tallest = max(tallest, text)
    }
    return CGSize(width: card, height: padding + (stacked ? reserve + tallest : max(icon, tallest)))
  }

  func containsApp(_ id: String) -> Bool { source.indexPath(for: id) != nil }

  func reveal(_ id: String) {
    guard let path = source.indexPath(for: id) else { return }
    layoutIfNeeded()
    scrollToItem(at: path, at: .centeredHorizontally, animated: false)
    layoutIfNeeded()
    #if os(iOS)
      emphasizedID = id
      if let cell = cellForItem(at: path) { decorate(cell, id: id) }
    #endif
    tracker?.schedule()
  }

  private func decorate(_ cell: UICollectionViewCell, id: String) {
    #if os(iOS)
      cell.contentView.layer.borderColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
      cell.contentView.layer.borderWidth = emphasizedID == id ? 1.5 : 0
      cell.contentView.backgroundColor =
        emphasizedID == id
        ? UIColor.systemBlue.withAlphaComponent(0.12) : .secondarySystemBackground
      if emphasizedID == id {
        cell.accessibilityTraits.insert(.selected)
      } else {
        cell.accessibilityTraits.remove(.selected)
      }
    #endif
  }

  func clearEmphasis() {
    guard let id = emphasizedID else { return }
    emphasizedID = nil
    if let path = source.indexPath(for: id), let cell = cellForItem(at: path) { decorate(cell, id: id) }
  }

  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { onDrag?() }
  func scrollViewDidScroll(_ scrollView: UIScrollView) { tracker?.viewportChanged() }
  func collectionView(
    _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
    forItemAt indexPath: IndexPath
  ) { tracker?.schedule() }

  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    deselectItem(at: indexPath, animated: false)
    #if os(iOS)
      guard !DefaultMoreAppsPresenter.isCovered(self) else { return }
    #endif
    guard let id = source.itemIdentifier(for: indexPath) else { return }
    onFocus?(id)
    store.send(.selected(appID: id))
  }

  #if os(tvOS)
    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
      preferredID.flatMap { source.indexPath(for: $0) }
    }

    func collectionView(
      _ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
      with coordinator: UIFocusAnimationCoordinator
    ) {
      guard let path = context.nextFocusedIndexPath, let id = source.itemIdentifier(for: path) else { return }
      preferredID = id
      onFocus?(id)
      if let frame = layoutAttributesForItem(at: path)?.frame {
        scrollRectToVisible(
          frame.insetBy(dx: -min(flow.sectionInset.left, flow.sectionInset.right), dy: 0),
          animated: !UIAccessibility.isReduceMotionEnabled)
      }
    }
  #endif
}
