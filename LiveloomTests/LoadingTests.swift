import XCTest
@testable import Liveloom

/// loadInOrder: concurrent, at most `width` at once, results in index order, and nothing leaked on failure or cancel.
@MainActor
final class LoadingTests: XCTestCase {
    /// Counts loads running at once; each finishes after a delay that shrinks with the index, so they land out of order.
    final class Probe: @unchecked Sendable {
        let lock = NSLock()
        var running = 0, peak = 0
        func enter() { lock.withLock { running += 1; peak = max(peak, running) } }
        func leave() { lock.withLock { running -= 1 } }
    }

    func testRunsFourAtATimeAndKeepsOrder() async throws {
        let probe = Probe()
        var readyOrder: [Int] = []
        let results = try await loadInOrder(10, load: { i in
            probe.enter()
            defer { probe.leave() }
            try await Task.sleep(nanoseconds: UInt64(10 - i) * 20_000_000)
            return i * 10
        }, ready: { i, v in XCTAssertEqual(v, i * 10); readyOrder.append(i) }, discard: { _ in XCTFail("discarded on success") })
        XCTAssertEqual(results, (0..<10).map { $0 * 10 })
        XCTAssertEqual(probe.peak, 4)
        XCTAssertEqual(Set(readyOrder), Set(0..<10))
        XCTAssertNotEqual(readyOrder, Array(0..<10), "ready should report as items land, not in pick order")
    }

    func testFailureDiscardsEveryResult() async {
        // Item 5 fails while 4, 6, 7 are still running; those that finish anyway must be discarded too.
        var made: Set<Int> = [], discarded: Set<Int> = []
        do {
            _ = try await loadInOrder(10, load: { i in
                if i == 5 { try await Task.sleep(nanoseconds: 50_000_000); throw CollageError("bad item") }
                try? await Task.sleep(nanoseconds: 30_000_000) // ignores cancellation, like a file copy would
                return i
            }, ready: { i, _ in made.insert(i) }, discard: { discarded.insert($0) })
            XCTFail("should have thrown")
        } catch {
            XCTAssertEqual(error.localizedDescription, "bad item")
        }
        XCTAssertFalse(discarded.isEmpty)
        XCTAssertTrue(made.isSubset(of: discarded), "a ready result was kept: \(made.subtracting(discarded))")
        XCTAssertFalse(discarded.contains(5))
    }

    func testCancelDiscardsEveryResult() async {
        var discarded: Set<Int> = []
        let task = Task { @MainActor in
            try await loadInOrder(12, load: { i in
                try? await Task.sleep(nanoseconds: 100_000_000) // finishes even when cancelled
                return i
            }, ready: { _, _ in }, discard: { discarded.insert($0) })
        }
        try? await Task.sleep(nanoseconds: 150_000_000) // the first 4 are done, the next 4 running
        task.cancel()
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertFalse(discarded.isEmpty)
        XCTAssertTrue(discarded.isSubset(of: Set(0..<12)))
        XCTAssertLessThan(discarded.count, 12, "no new loads should start after cancel")
    }
}
