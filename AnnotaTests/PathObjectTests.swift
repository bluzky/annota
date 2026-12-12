//
//  PathObjectTests.swift
//  AnnotaTests
//
//  Unit tests for PathObject: geometry, hit testing, move/resize, save/copy.
//

import Testing
import SwiftUI
@testable import AnotarCanvas

@MainActor
struct PathObjectTests {
    private let square = [
        PathNode(point: CGPoint(x: 0, y: 0)),
        PathNode(point: CGPoint(x: 100, y: 0)),
        PathNode(point: CGPoint(x: 100, y: 100)),
        PathNode(point: CGPoint(x: 0, y: 100)),
    ]

    @Test func boundsFollowNodes() {
        let path = PathObject(nodes: square)
        #expect(path.position == .zero)
        #expect(path.size == CGSize(width: 100, height: 100))
    }

    @Test func curveBoundsIncludeTheBulge() {
        // A curve bulging above the line between its two points
        let curve = PathObject(nodes: [
            PathNode(point: CGPoint(x: 0, y: 100), controlOut: CGPoint(x: 0, y: 0)),
            PathNode(point: CGPoint(x: 100, y: 100), controlIn: CGPoint(x: 100, y: 0)),
        ])
        #expect(curve.position.y < 100)
        #expect(curve.position.y > 0) // handles themselves are not part of the bounds
    }

    @Test func openPathIsHitOnItsOutlineOnly() {
        let path = PathObject(nodes: square, isClosed: false, fillOpacity: 1)
        #expect(path.hitTest(CGPoint(x: 50, y: 1), threshold: 4) != nil)
        #expect(path.hitTest(CGPoint(x: 50, y: 50), threshold: 4) == nil)
    }

    @Test func filledClosedPathIsHitInside() {
        let filled = PathObject(nodes: square, isClosed: true, fillOpacity: 1)
        let hollow = PathObject(nodes: square, isClosed: true, fillOpacity: 0)
        #expect(filled.hitTest(CGPoint(x: 50, y: 50), threshold: 4) != nil)
        #expect(hollow.hitTest(CGPoint(x: 50, y: 50), threshold: 4) == nil)
    }

    @Test func movingAndResizingMovesNodesAndHandles() {
        var path = PathObject(nodes: [
            PathNode(point: CGPoint(x: 0, y: 0), controlOut: CGPoint(x: 50, y: 0)),
            PathNode(point: CGPoint(x: 100, y: 100)),
        ])
        path.position = CGPoint(x: 10, y: 20)
        #expect(path.nodes[0].point == CGPoint(x: 10, y: 20))
        #expect(path.nodes[0].controlOut == CGPoint(x: 60, y: 20))

        path.size = CGSize(width: 200, height: 200)
        #expect(path.nodes[1].point == CGPoint(x: 210, y: 220))
    }

    @Test func survivesSaveAndCopy() throws {
        let path = PathObject(
            nodes: [PathNode(point: .zero, controlOut: CGPoint(x: 5, y: 5)), PathNode(point: CGPoint(x: 40, y: 10))],
            isClosed: true,
            strokeWidth: 3,
            fillOpacity: 0.5
        )
        let decoded = try JSONDecoder().decode(PathObject.self, from: JSONEncoder().encode(path))
        #expect(decoded.nodes == path.nodes)
        #expect(decoded.isClosed)
        #expect(decoded.strokeWidth == 3)
        #expect(decoded.fillOpacity == 0.5)

        let copy = path.copied(newId: UUID(), zIndex: 2, offset: CGPoint(x: 10, y: 0))
        #expect(copy.nodes[1].point == CGPoint(x: 50, y: 10))
        #expect(copy.nodes[0].controlOut == CGPoint(x: 15, y: 5))
    }
}
