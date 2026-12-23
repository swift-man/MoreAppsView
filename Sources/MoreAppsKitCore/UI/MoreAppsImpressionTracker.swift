//
//  MoreAppsImpressionTracker.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/17/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if canImport(UIKit)
  import ComposableArchitecture
  import UIKit

  /// Observes the host only while the rendered catalog has unseen cards.
  @MainActor
  final class MoreAppsImpressionTracker {
    private weak var row: UIView?
    private weak var collectionView: UICollectionView?
    private let store: StoreOf<MoreAppsFeature>
    private let itemID: (IndexPath) -> MoreApp.ID?
    private let visibility = MoreAppsVisibility()
    private var sessionID: Int?
    private var pending = Set<MoreApp.ID>()
    private var checkTask: Task<Void, Never>?
    var isObserving: Bool { visibility.isObserving }

    init(
      row: UIView, collectionView: UICollectionView, store: StoreOf<MoreAppsFeature>,
      itemID: @escaping (IndexPath) -> MoreApp.ID?
    ) {
      self.row = row
      self.collectionView = collectionView
      self.store = store
      self.itemID = itemID
    }

    func update(apps: [MoreApp], sessionID: Int) {
      self.sessionID = sessionID
      // A limit change can hide previously impressed IDs without starting a session.
      pending = Set(apps.map(\.id)).subtracting(store.impressedAppIDs)
      visibility.resetSampling()
      if pending.isEmpty {
        stop()
      } else {
        hostChanged()
      }
    }

    func stop() {
      checkTask?.cancel()
      checkTask = nil
      visibility.stopObserving()
    }

    func hostChanged() {
      guard !pending.isEmpty, let row else { return }
      guard row.window != nil else { return stop() }
      observeHosts(of: row)
      schedule()
    }

    private func observeHosts(of row: UIView) {
      visibility.observeHosts(of: row) { [weak self] in self?.schedule() }
    }

    func viewportChanged() {
      guard !pending.isEmpty else { return }
      visibility.resetSampling()
      schedule()
    }

    func refresh() {
      guard !pending.isEmpty else { return }
      visibility.resetSampling()
      // Rebinding cancels the old host's retry. Arm the new one only afterwards.
      hostChanged()
      visibility.recheckAfterLayerChange()
    }

    func schedule() {
      guard !pending.isEmpty, checkTask == nil, row?.window != nil else { return }
      checkTask = Task { @MainActor [weak self] in
        guard !Task.isCancelled, let self else { return }
        checkTask = nil
        checkVisibleCards()
      }
    }

    func waitForCheck() async {
      await checkTask?.value
    }

    private func checkVisibleCards() {
      // Every check ends its wake-up, whether it sampled cards or returned early.
      // A later check must not measure its delay from it.
      defer { visibility.forgetWokenRecheck() }
      guard let row, row.window != nil, let collectionView, sessionID == store.dataSessionID else { return }
      observeHosts(of: row)
      guard !row.isHidden, !collectionView.isHidden else { return }
      for path in collectionView.indexPathsForVisibleItems {
        guard let id = itemID(path), pending.contains(id),
          let cell = collectionView.cellForItem(at: path) as? MoreAppCardCell,
          cell.representedAppID == id, visibility.isVisible(cell, appID: id)
        else { continue }
        store.send(.itemBecameVisible(appID: id))
        if store.impressedAppIDs.contains(id) { pending.remove(id) }
        if pending.isEmpty { return stop() }
      }
    }
  }
#endif
