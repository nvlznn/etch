import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Etch

struct TileReorderTests {
    let tile = CGSize(width: 118, height: 118)

    @Test func middleOfATileMoves() {
        #expect(TileReorder.shouldMove(at: CGPoint(x: 59, y: 59), in: tile))
        #expect(TileReorder.shouldMove(at: CGPoint(x: 40, y: 80), in: tile))
    }

    /// Held on the line between two rows, a move puts the neighbour under the finger, which moves
    /// the tile straight back, forever. Edges and corners must not count.
    @Test func edgesAndCornersDoNotMove() {
        #expect(!TileReorder.shouldMove(at: CGPoint(x: 57, y: 121), in: tile))
        #expect(!TileReorder.shouldMove(at: CGPoint(x: 15, y: 6), in: tile))
        #expect(!TileReorder.shouldMove(at: CGPoint(x: 59, y: 4), in: tile))
        #expect(!TileReorder.shouldMove(at: CGPoint(x: 2, y: 59), in: tile))
    }

    /// Three 118-point tiles across, 12 apart, rows 14 apart.
    let layout = TileReorder.Layout(
        columns: 3, tileSize: CGSize(width: 118, height: 118), spacing: CGSize(width: 12, height: 14)
    )

    @Test func middleOfASlotGivesItsIndex() {
        #expect(TileReorder.slot(at: CGPoint(x: 59, y: 59), in: layout, count: 7) == 0)
        #expect(TileReorder.slot(at: CGPoint(x: 130 + 59, y: 59), in: layout, count: 7) == 1)
        #expect(TileReorder.slot(at: CGPoint(x: 260 + 59, y: 132 + 59), in: layout, count: 7) == 5)
        #expect(TileReorder.slot(at: CGPoint(x: 59, y: 264 + 59), in: layout, count: 7) == 6)
    }

    /// Gaps, slot edges and empty slots after the last tile hold the tile where it is.
    @Test func gapsEdgesAndEmptySlotsDoNotMove() {
        #expect(TileReorder.slot(at: CGPoint(x: 124, y: 59), in: layout, count: 7) == nil)
        #expect(TileReorder.slot(at: CGPoint(x: 59, y: 125), in: layout, count: 7) == nil)
        #expect(TileReorder.slot(at: CGPoint(x: 133, y: 59), in: layout, count: 7) == nil)
        #expect(TileReorder.slot(at: CGPoint(x: 130 + 59, y: 264 + 59), in: layout, count: 7) == nil)
        #expect(TileReorder.slot(at: CGPoint(x: 400, y: 59), in: layout, count: 7) == nil)
        #expect(TileReorder.slot(at: CGPoint(x: -5, y: 59), in: layout, count: 7) == nil)
    }

    /// The bug this layout math fixes: after a move, the held slot is the dragged tile's own, so
    /// a finger that stays put asks for the same slot and nothing moves back.
    @Test func holdingStillAfterAMoveStaysPut() {
        var order = Array(0..<7)
        let finger = CGPoint(x: 260 + 59, y: 132 + 59)
        let dragged = 0
        for _ in 0..<5 {
            guard let to = TileReorder.slot(at: finger, in: layout, count: order.count),
                  let from = order.firstIndex(of: dragged), to != from else { continue }
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
        #expect(order == [1, 2, 3, 4, 5, 0, 6])
    }

    @Test func anUnmeasuredGridDoesNotMove() {
        let unmeasured = TileReorder.Layout(columns: 3, tileSize: .zero, spacing: .zero)
        #expect(TileReorder.slot(at: CGPoint(x: 10, y: 10), in: unmeasured, count: 3) == nil)
    }

    @Test func anUnmeasuredTileStillMoves() {
        #expect(TileReorder.shouldMove(at: CGPoint(x: 1, y: 1), in: .zero))
    }
}
