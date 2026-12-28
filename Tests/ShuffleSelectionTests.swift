// SPDX-License-Identifier: GPL-3.0-only
import XCTest

final class ShuffleSelectionTests: XCTestCase {
    func testNeverRepeatsLastSuccessfulDesign() {
        for _ in 0..<100 {
            XCTAssertEqual(ShuffleSelection.next(from: ["a", "b"], excluding: "a"), "b")
        }
    }

    func testDeduplicatesAndExcludesLast() {
        XCTAssertEqual(
            ShuffleSelection.candidates(from: ["a", "b", "b", "c"], excluding: "a"),
            ["b", "c"]
        )
    }

    func testEmptyAndOnlyPreviousHaveNoCandidate() {
        XCTAssertNil(ShuffleSelection.next(from: [], excluding: nil))
        XCTAssertNil(ShuffleSelection.next(from: ["a"], excluding: "a"))
    }
}
