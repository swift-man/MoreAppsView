//
//  MoreAppsVisiblePolygon.swift
//  MoreAppsKit
//
//  Created by SwiftMan on 12/14/26.
//  Copyright © 2026 MoreAppsKit. All rights reserved.
//

import CoreGraphics

/// Keeps the actual clipped outline across rotations instead of expanding it to a bounding box.
struct MoreAppsVisiblePolygon {
  private var vertices: [CGPoint]

  init(_ rect: CGRect) {
    vertices = [
      CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
      CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
    ]
  }

  mutating func convert(_ transform: (CGPoint) -> CGPoint) {
    vertices = vertices.map(transform)
  }

  mutating func clip(to bounds: CGRect) -> Bool {
    guard !bounds.isEmpty else { return false }
    clip { $0.x - bounds.minX }
    clip { bounds.maxX - $0.x }
    clip { $0.y - bounds.minY }
    clip { bounds.maxY - $0.y }
    guard vertices.count >= 3 else { return false }
    // A convex polygon must contain a nondegenerate triangle, not just touch an edge.
    let origin = vertices[0]
    var area: CGFloat = 0
    for index in 2..<vertices.count {
      let a = vertices[index - 1]
      let b = vertices[index]
      let cross = (a.x - origin.x) * (b.y - origin.y) - (a.y - origin.y) * (b.x - origin.x)
      area += abs(cross)
    }
    return area > 1e-8
  }

  // Sutherland–Hodgman clipping against one half-plane. Positive distances are inside.
  private mutating func clip(distance: (CGPoint) -> CGFloat) {
    guard var previous = vertices.last else { return }
    var start = distance(previous)
    var result: [CGPoint] = []
    for point in vertices {
      let end = distance(point)
      if (start < 0) != (end < 0) {
        let t = start / (start - end)
        result.append(CGPoint(x: previous.x + t * (point.x - previous.x), y: previous.y + t * (point.y - previous.y)))
      }
      if end >= 0 { result.append(point) }
      previous = point
      start = end
    }
    vertices = result
  }
}
