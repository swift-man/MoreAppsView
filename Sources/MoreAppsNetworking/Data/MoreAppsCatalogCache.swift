//
//  MoreAppsCatalogCache.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/19/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import CryptoKit
import Foundation

/// Best-effort cache for public screen catalogs. Never put endpoint credentials in filenames.
actor MoreAppsCatalogCache {
  static let shared = MoreAppsCatalogCache(directory: URL.cachesDirectory.appending(path: "MoreAppsKit"))
  private let directory: URL
  // In start order. Only a successful disk write supersedes older requests.
  private var revisions: [URL: [UUID]] = [:]

  init(directory: URL) { self.directory = directory }

  private func file(_ url: URL) -> URL {
    let key = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appending(path: key)
  }

  func begin(_ url: URL) -> UUID {
    let revision = UUID()
    revisions[url, default: []].append(revision)
    return revision
  }

  func finish(_ url: URL, revision: UUID, data: Data?) {
    guard var pending = revisions[url], let index = pending.firstIndex(of: revision) else { return }
    pending.remove(at: index)
    defer { revisions[url] = pending.isEmpty ? nil : pending }
    guard let data, !Task.isCancelled else { return }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to: file(url), options: .atomic)
      pending.removeFirst(index)
    } catch {
      // A disk error must not invalidate another in-flight response.
    }
  }

  func read(_ url: URL, limit: Int) -> Data? {
    guard let handle = try? FileHandle(forReadingFrom: file(url)) else { return nil }
    defer { try? handle.close() }
    guard let bytes = try? handle.read(upToCount: min(limit, Int.max - 1) + 1), bytes.count <= limit else { return nil }
    return bytes
  }
}
