//
//  MacMoreAppsView.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

#if os(macOS)
  import ComposableArchitecture
  import SwiftUI

  private enum RowID: Hashable {
    case category(String)
    case other
  }

  extension MoreAppsSection {
    fileprivate var rowID: RowID {
      apps.first?.category.map { .category($0.id) } ?? .other
    }
  }

  /// Native macOS banner or grouped catalog, backed by the shared reducer.
  @MainActor
  public struct MoreAppsView: View {
    private let apps: [MoreApp]?
    // Keep the initial provider for retries across body updates. The enclosing
    // screen uses .id(input) to reset both the provider and store together.
    @State private var provider: MoreAppsProviderClient?
    private let initialID: String?
    private let configuration: MoreAppsConfiguration
    private let imageLoader: any MoreAppsImageLoading
    private let onEvent: ((MoreAppsEvent) -> Void)?
    @State private var store: StoreOf<MoreAppsFeature>?
    @FocusState private var focus: String?
    @State private var initialTarget: String?
    @State private var rowPosition: RowID?
    @State private var revealed = false

    /// Displays a horizontal strip using an injected artwork loader.
    public init(
      apps: [MoreApp], configuration: MoreAppsConfiguration = .default,
      imageLoader: any MoreAppsImageLoading, onEvent: ((MoreAppsEvent) -> Void)? = nil
    ) {
      self.apps = apps
      _provider = State(initialValue: nil)
      initialID = nil
      self.configuration = configuration
      self.imageLoader = imageLoader
      self.onEvent = onEvent
    }

    /// Retains the initial provider for retries. Change the view identity to replace it.
    package init(
      provider: any MoreAppsProviding, focusedAppID: String?, configuration: MoreAppsConfiguration,
      imageLoader: any MoreAppsImageLoading, onEvent: ((MoreAppsEvent) -> Void)?
    ) {
      apps = nil
      _provider = State(initialValue: MoreAppsProviderClient(provider))
      initialID = focusedAppID
      self.configuration = configuration
      self.imageLoader = imageLoader
      self.onEvent = onEvent
    }

    /// Renders only destinations available to this Mac.
    public var body: some View {
      Group {
        if let store {
          content(store)
            .task(id: onEvent == nil ? nil : store.pendingEvents.last?.id) { deliver(store) }
            .onChange(of: apps) { _, items in
              if let items { store.send(.setApps(items)) }
            }
            .onChange(of: configuration) { _, options in
              store.send(.setMaximumNumberOfItems(options.maximumNumberOfItems))
              store.send(.setAllowedCustomDeepLinkSchemes(options.allowedCustomDeepLinkSchemes))
            }
        } else {
          Color.clear.frame(height: 0).onAppear { start() }
        }
      }
    }

    private func start() {
      guard store == nil else { return }
      let session = Store(
        initialState: MoreAppsFeature.State(
          maximumNumberOfItems: configuration.maximumNumberOfItems,
          allowedCustomDeepLinkSchemes: configuration.allowedCustomDeepLinkSchemes
        )
      ) {
        MoreAppsFeature()
      } withDependencies: {
        $0.moreAppsEnvironment = .live
      }
      store = session
      if let provider { session.send(.load(provider)) }
      if let apps { session.send(.setApps(apps)) }
    }

    private func deliver(_ session: StoreOf<MoreAppsFeature>) {
      guard let onEvent, !Task.isCancelled else { return }
      // Multiple cards can become visible in the same layout pass.
      // Drain that snapshot without depending on a redraw for each event.
      for next in session.pendingEvents {
        session.send(.eventDelivered(next.id))
        onEvent(next.event)
      }
    }

    @ViewBuilder private func content(_ session: StoreOf<MoreAppsFeature>) -> some View {
      if let provider {
        let rows = MoreAppsSection.grouped(session.apps)
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 20) {
            alignedWithCards(heading)
            alignedWithCards(status(session, provider))
            ForEach(rows, id: \.rowID) { row in
              VStack(alignment: .leading, spacing: 12) {
                if let title = row.title {
                  alignedWithCards(Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader))
                }
                shelf(row.apps, session)
              }
              .id(row.rowID)
            }
          }
          .scrollTargetLayout()
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(24)
          .onChange(of: session.dataSessionID, initial: true) { _, _ in
            guard !revealed, session.dataSessionID > 0 else { return }
            revealed = true
            guard let initialID,
              let row = rows.first(where: { $0.apps.contains { $0.id == initialID } })
            else { return }
            rowPosition = row.rowID
            initialTarget = initialID
          }
        }
        .scrollPosition(id: $rowPosition, anchor: .center)
      } else if !session.apps.isEmpty || !configuration.hidesWhenEmpty {
        VStack(alignment: .leading) {
          alignedWithCards(heading)
          shelf(session.apps, session)
        }
      } else {
        Color.clear.frame(height: 0)
      }
    }

    // The one inset around a shelf's cards. Headings and notices share its edges.
    private var cardInsets: EdgeInsets { configuration.contentInsets }

    private func alignedWithCards(_ view: some View) -> some View {
      view
        .padding(.leading, cardInsets.leading)
        .padding(.trailing, cardInsets.trailing)
    }

    @ViewBuilder private var heading: some View {
      if configuration.showsTitle {
        Text(configuration.title ?? String(localized: "more_apps_title", bundle: .module))
          .font(provider == nil ? .headline : .largeTitle.bold()).accessibilityAddTraits(.isHeader)
      }
    }

    @ViewBuilder private func status(_ session: StoreOf<MoreAppsFeature>, _ client: MoreAppsProviderClient) -> some View
    {
      if session.isLoading {
        ProgressView(String(localized: "more_apps_loading", bundle: .module))
      } else if session.showingCache || session.lastLoadFailed {
        HStack {
          Text(
            session.showingCache
              ? String(localized: "more_apps_cached", bundle: .module)
              : String(localized: "more_apps_error", bundle: .module))
          Button(
            session.showingCache
              ? String(localized: "more_apps_refresh", bundle: .module)
              : String(localized: "more_apps_retry", bundle: .module)
          ) { session.send(.load(client)) }
        }
      } else if session.apps.isEmpty {
        Text("more_apps_empty", bundle: .module)
      }
    }

    private func shelf(_ items: [MoreApp], _ session: StoreOf<MoreAppsFeature>) -> some View {
      return ScrollViewReader { horizontal in
        ScrollView(.horizontal) {
          LazyHStack(spacing: configuration.cardSpacing) {
            ForEach(items) { app in
              MacAppCard(
                app: app, configuration: configuration, loader: imageLoader,
                sessionID: session.dataSessionID,
                impress: {
                  session.send(.itemBecameVisible(appID: app.id))
                }
              ) {
                session.send(.selected(appID: app.id))
              }
              .focused($focus, equals: app.id)
              .id(app.id)
            }
          }
          .padding(cardInsets)
        }
        .fixedSize(horizontal: false, vertical: true)
        .task(id: initialTarget) {
          guard let id = initialTarget, items.contains(where: { $0.id == id }) else { return }
          await Task.yield()
          guard !Task.isCancelled else { return }
          horizontal.scrollTo(id, anchor: .center)
          initialTarget = nil
          focus = id
        }
        .onChange(of: focus) { _, id in
          guard let id, items.contains(where: { $0.id == id }) else { return }
          horizontal.scrollTo(id, anchor: .center)
        }
      }
    }
  }

  /// SwiftUI banner name shared with iOS and tvOS.
  public typealias MoreAppsSwiftUIView = MoreAppsView
#endif
