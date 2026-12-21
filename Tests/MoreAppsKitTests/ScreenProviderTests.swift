//
//  ScreenProviderTests.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/21/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import Foundation
import Testing
import os

@testable import MoreAppsKit
@testable import MoreAppsNetworking

struct ScreenProviderTests {
  private final class Scenario: Sendable {
    let requests = OSAllocatedUnfairLock(initialState: 0)
    let started = AsyncTestSignal()
    let firstStopped = AsyncTestSignal()
    // The closure only schedules work. URLProtocol and its client stay on the loading run loop.
    let releaseSecond = OSAllocatedUnfairLock<(() -> Void)?>(uncheckedState: nil)
  }

  private final class CatalogProtocol: URLProtocol {
    static let scenarios = OSAllocatedUnfairLock(initialState: [URL: Scenario]())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private var stopped = false
    private var onStop: AsyncTestSignal?

    override func stopLoading() {
      stopped = true
      onStop?.signal()
    }

    override func startLoading() {
      guard let url = request.url, let scenario = Self.scenarios.withLock({ $0[url] }) else {
        client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
        return
      }
      let index = scenario.requests.withLock { count in
        count += 1
        return count
      }
      if index == 1 { onStop = scenario.firstStopped }
      // Publish the release action before signaling that both requests are in flight.
      if index == 2 {
        let loop = CFRunLoopGetCurrent()!
        scenario.releaseSecond.withLockUnchecked { release in
          release = { [weak self] in
            CFRunLoopPerformBlock(loop, RunLoop.Mode.default.rawValue as CFString) { self?.succeed(url) }
            CFRunLoopWakeUp(loop)
          }
        }
      }
      scenario.started.signal()
      if index > 2 { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    }

    private func succeed(_ url: URL) {
      guard !stopped else { return }
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
      let body = Data(
        """
        [{"id":"survivor","bundleIdentifier":"example.app","name":"Survivor","sortOrder":0,
          "destinations":[{"platform":"iOS","appStoreURL":"https://apps.apple.com/app/id100"}]}]
        """.utf8)
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: body)
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func sessionReuseAcrossConcurrentLoadsAndRetry() async throws {
    let creations = OSAllocatedUnfairLock(initialState: 0)
    let url = try #require(URL(string: "https://example.invalid/\(UUID().uuidString)"))
    let scenario = Scenario()
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let cache = MoreAppsCatalogCache(directory: directory)
    CatalogProtocol.scenarios.withLock { $0[url] = scenario }
    defer {
      CatalogProtocol.scenarios.withLock { $0[url] = nil }
      try? FileManager.default.removeItem(at: directory)
    }
    @Sendable func makeRemote() -> RemoteJSONMoreAppsProvider {
      creations.withLock { $0 += 1 }
      let configuration = URLSessionConfiguration.ephemeral
      configuration.protocolClasses = [CatalogProtocol.self]
      configuration.timeoutIntervalForRequest = 20
      configuration.timeoutIntervalForResource = 20
      return RemoteJSONMoreAppsProvider(
        url: url, sessionConfiguration: configuration, maximumResponseByteCount: 4096, screenCache: cache)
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
    await scenario.firstStopped.wait()
    await #expect(throws: CancellationError.self) { try await first.value }
    scenario.releaseSecond.withLockUnchecked { release in
      release?()
      release = nil
    }
    let fresh = try await second
    #expect(!fresh.restored)
    #expect(fresh.apps.map(\.id) == ["survivor"])
    let retry = try await provider.screenCatalog()
    #expect(retry.restored)
    #expect(retry.apps == fresh.apps)
    #expect(creations.withLock { $0 } == 1)
    #expect(scenario.requests.withLock { $0 } == 3)

    let another = ScreenProvider(remote: makeRemote())
    #expect(try await another.fetchApps() == fresh.apps)
    #expect(creations.withLock { $0 } == 2)
    #expect(scenario.requests.withLock { $0 } == 4)
  }
}
