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
  private final class Scenario: Sendable {
    let requests = OSAllocatedUnfairLock(initialState: 0)
    let started = AsyncTestSignal()
    let releaseSecond = AsyncTestSignal()
  }

  private final class OfflineProtocol: URLProtocol {
    static let scenarios = OSAllocatedUnfairLock(initialState: [URL: Scenario]())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
      guard let url = request.url, let scenario = Self.scenarios.withLock({ $0[url] }) else {
        client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
        return
      }
      let index = scenario.requests.withLock { count in
        count += 1
        return count
      }
      scenario.started.signal()
      // Leave the first request in flight until the test cancels it.
      if index == 1 { return }
      if index == 2 {
        Task {
          await scenario.releaseSecond.wait()
          client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
        return
      }
      client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
  }

  @Test
  func sessionReuseAcrossConcurrentLoadsAndRetry() async throws {
    let creations = OSAllocatedUnfairLock(initialState: 0)
    let url = try #require(URL(string: "https://example.invalid/\(UUID().uuidString)"))
    let scenario = Scenario()
    OfflineProtocol.scenarios.withLock { $0[url] = scenario }
    defer { OfflineProtocol.scenarios.withLock { $0[url] = nil } }
    @Sendable func makeRemote() -> RemoteJSONMoreAppsProvider {
      creations.withLock { $0 += 1 }
      let configuration = URLSessionConfiguration.ephemeral
      configuration.protocolClasses = [OfflineProtocol.self]
      return RemoteJSONMoreAppsProvider(url: url, sessionConfiguration: configuration)
    }
    let provider = ScreenProvider(remote: makeRemote())
    #expect(creations.withLock { $0 } == 0)
    let first = Task { try await provider.fetchApps() }
    defer { first.cancel() }
    await scenario.started.wait()
    async let second = provider.screenCatalog()
    await scenario.started.wait(forCount: 2)
    #expect(creations.withLock { $0 } == 1)
    first.cancel()
    await #expect(throws: CancellationError.self) { try await first.value }
    scenario.releaseSecond.signal()
    do {
      _ = try await second
      Issue.record("Expected the second request to fail offline")
    } catch RemoteJSONMoreAppsProviderError.network {
      // Cancelling the first request must not cancel the second.
    }
    await #expect(throws: RemoteJSONMoreAppsProviderError.self) { try await provider.fetchApps() }
    #expect(creations.withLock { $0 } == 1)
    #expect(scenario.requests.withLock { $0 } == 3)

    let another = ScreenProvider(remote: makeRemote())
    await #expect(throws: RemoteJSONMoreAppsProviderError.self) { try await another.fetchApps() }
    #expect(creations.withLock { $0 } == 2)
  }
}
