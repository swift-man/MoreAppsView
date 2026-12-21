//
//  ScreenProviderTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/21/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation
import MoreAppsNetworking
import Testing
import os

@testable import MoreAppsKit

struct ScreenProviderTests {
  private final class OfflineProtocol: URLProtocol {
    static let requests = OSAllocatedUnfairLock(initialState: 0)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
      Self.requests.withLock { $0 += 1 }
      client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
  }

  @Test
  func sessionReuseAcrossConcurrentLoadsAndRetry() async throws {
    let creations = OSAllocatedUnfairLock(initialState: 0)
    let url = try #require(URL(string: "https://example.invalid/\(UUID().uuidString)"))
    @Sendable func makeRemote() -> RemoteJSONMoreAppsProvider {
      creations.withLock { $0 += 1 }
      let configuration = URLSessionConfiguration.ephemeral
      configuration.protocolClasses = [OfflineProtocol.self]
      return RemoteJSONMoreAppsProvider(url: url, sessionConfiguration: configuration)
    }
    let initial = OfflineProtocol.requests.withLock { $0 }
    let provider = ScreenProvider(remote: makeRemote())
    #expect(creations.withLock { $0 } == 0)
    async let first = try? provider.fetchApps()
    async let second = try? provider.screenCatalog()
    let results = await (first, second)
    #expect(results.0 == nil)
    #expect(results.1 == nil)
    await #expect(throws: RemoteJSONMoreAppsProviderError.self) { try await provider.fetchApps() }
    #expect(creations.withLock { $0 } == 1)
    #expect(OfflineProtocol.requests.withLock { $0 } == initial + 3)

    let another = ScreenProvider(remote: makeRemote())
    await #expect(throws: RemoteJSONMoreAppsProviderError.self) { try await another.fetchApps() }
    #expect(creations.withLock { $0 } == 2)
  }
}
