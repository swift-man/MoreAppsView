//
//  MoreAppsProviding.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 8/1/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation

/// A source capable of asynchronously supplying app promotion metadata.
public protocol MoreAppsProviding: Sendable {
  /// Fetches the unfiltered app catalog.
  ///
  /// - Returns: App metadata that MoreAppsKit will filter for the host.
  func fetchApps() async throws -> [MoreApp]
}

package typealias ScreenCatalog = (apps: [MoreApp], restored: Bool)

package protocol ScreenCatalogProviding: MoreAppsProviding {
  func screenCatalog() async throws -> ScreenCatalog
}

/// A sendable closure-based provider used at TCA effect boundaries.
struct MoreAppsProviderClient: MoreAppsProviding, Sendable {
  let catalog: @Sendable () async throws -> ScreenCatalog

  /// Creates a provider client from an asynchronous operation.
  ///
  /// - Parameter fetch: The operation that supplies an app catalog.
  init(
    fetch: @escaping @Sendable () async throws -> [MoreApp]
  ) {
    catalog = { (try await fetch(), false) }
  }

  /// Creates a client that forwards to another provider.
  ///
  /// - Parameter provider: The provider to wrap.
  init(_ provider: any MoreAppsProviding) {
    catalog = {
      if let screen = provider as? any ScreenCatalogProviding { return try await screen.screenCatalog() }
      return (try await provider.fetchApps(), false)
    }
  }

  /// Fetches the unfiltered app catalog.
  func fetchApps() async throws -> [MoreApp] {
    try await catalog().apps
  }
}
