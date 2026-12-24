//
//  MoreAppsScreen.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import MoreAppsKitCore
import MoreAppsNetworking
import SwiftUI

actor ScreenProvider: ScreenCatalogProviding {
  private let makeRemote: @Sendable () -> RemoteJSONMoreAppsProvider
  // Initialize once before the first suspension, even for concurrent loads.
  private lazy var remote = makeRemote()

  // Defer Alamofire session creation until a load actually starts.
  init(remote: @autoclosure @escaping @Sendable () -> RemoteJSONMoreAppsProvider) {
    makeRemote = remote
  }

  func fetchApps() async throws -> [MoreApp] {
    try await screenCatalog().apps
  }

  func screenCatalog() async throws -> ScreenCatalog {
    try Task.checkCancellation()
    return try await remote.screenCatalog()
  }
}

#if canImport(UIKit)
  import UIKit

  @MainActor
  public extension MoreAppsScreenView {
    /// Loads a public HTTPS catalog, falling back to the last valid response for this URL.
    /// Pass a stable app ID to reveal it once when the screen opens.
    convenience init(url: URL, focusedAppID: String? = nil, allowedCustomDeepLinkSchemes: Set<String> = []) {
      self.init(
        catalog: ScreenProvider(remote: RemoteJSONMoreAppsProvider(url: url)),
        focusedAppID: focusedAppID, schemes: allowedCustomDeepLinkSchemes)
    }

    fileprivate convenience init(catalog: any MoreAppsProviding, focusedAppID: String?, schemes: Set<String>) {
      self.init(
        provider: catalog,
        focusedAppID: focusedAppID,
        configuration: MoreAppsConfiguration(
          allowedCustomDeepLinkSchemes: schemes, selectionBehavior: .platformPresentation),
        imageLoader: MoreAppsImageLoader.shared, opener: DefaultMoreAppsOpener.shared)
    }
  }

  /// A complete, remote-backed catalog. Present it in a navigation destination or full-screen cover.
  @MainActor
  public struct MoreAppsScreen: View {
    private struct Input: Hashable {
      let url: URL
      let focusedAppID: String?
      let schemes: Set<String>
    }

    private let input: Input
    private let makeProvider: (URL) -> any MoreAppsProviding
    private let onEvent: ((MoreAppsEvent) -> Void)?

    /// Creates a screen. Changing the URL, initial target or trusted schemes starts a new session.
    public init(
      url: URL, focusedAppID: String? = nil, allowedCustomDeepLinkSchemes: Set<String> = [],
      onEvent: ((MoreAppsEvent) -> Void)? = nil
    ) {
      self.init(
        url: url, focusedAppID: focusedAppID, allowedCustomDeepLinkSchemes: allowedCustomDeepLinkSchemes,
        onEvent: onEvent, makeProvider: { ScreenProvider(remote: RemoteJSONMoreAppsProvider(url: $0)) })
    }

    init(
      url: URL, focusedAppID: String?, allowedCustomDeepLinkSchemes: Set<String> = [],
      onEvent: ((MoreAppsEvent) -> Void)? = nil, makeProvider: @escaping (URL) -> any MoreAppsProviding
    ) {
      self.makeProvider = makeProvider
      input = Input(url: url, focusedAppID: focusedAppID, schemes: allowedCustomDeepLinkSchemes)
      self.onEvent = onEvent
    }

    /// The catalog fills the proposed viewport and owns its scrolling.
    /// On Apple TV the artwork reaches the screen edges while rows stay inside the safe area.
    public var body: some View {
      #if os(tvOS)
        Host(input: input, onEvent: onEvent, makeProvider: makeProvider).id(input).ignoresSafeArea()
      #else
        Host(input: input, onEvent: onEvent, makeProvider: makeProvider).id(input)
      #endif
    }

    private struct Host: UIViewRepresentable {
      let input: Input
      let onEvent: ((MoreAppsEvent) -> Void)?
      let makeProvider: (URL) -> any MoreAppsProviding

      func makeUIView(context: Context) -> MoreAppsScreenView {
        let view = MoreAppsScreenView(
          catalog: makeProvider(input.url), focusedAppID: input.focusedAppID, schemes: input.schemes)
        view.onEvent = onEvent
        return view
      }

      func updateUIView(_ uiView: MoreAppsScreenView, context: Context) {
        uiView.onEvent = onEvent
      }
    }
  }
#endif
