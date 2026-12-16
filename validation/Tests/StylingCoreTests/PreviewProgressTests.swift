#if DEBUG
import Testing
@testable import StylingCore

@MainActor
struct PreviewProgressTests {
    typealias Results = StylingPreviewResults

    @Test func closingComparisonCancelsDetachedLegacyWorker() async {
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (gate, release) = AsyncStream<Void>.makeStream()
        let worker = Task.detached {
            for await _ in gate {}
            return Task.isCancelled
        }
        let comparison = Task { @MainActor in
            signal.finish()
            return await Results.awaitLegacy(worker)
        }
        // The same actor cannot resume this test until awaitLegacy suspends.
        for await _ in started {}
        comparison.cancel()
        release.finish()
        #expect(await comparison.value)
    }


    @Test(arguments: [true, false])
    func fasterSidePublishesFirst(slowLegacy: Bool) async {
        let (gate, release) = AsyncStream<Void>.makeStream()
        // Bound a serial regression without using elapsed time as the assertion.
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(2))
            release.finish()
        }
        defer { watchdog.cancel() }
        var shown: [String] = []
        await Results.compare(legacy: {
            if slowLegacy { for await _ in gate {} }
            return Results(looks: [], emptyMessage: "old")
        }, shadow: {
            if !slowLegacy { for await _ in gate {} }
            return Results(looks: [], emptyMessage: "new")
        }, showLegacy: {
            shown.append($0.emptyMessage)
            release.finish()
        }, showShadow: {
            shown.append($0.emptyMessage)
            release.finish()
        })
        #expect(shown == (slowLegacy ? ["new", "old"] : ["old", "new"]))
    }

    @Test func failureLeavesOtherSideIntact() async {
        enum Failure: Error { case fixture }
        var old: String?
        var new: String?
        await Results.compare(legacy: { Results(looks: [], emptyMessage: "old") },
                              shadow: { throw Failure.fixture },
                              showLegacy: { old = $0.emptyMessage },
                              showShadow: { new = $0.emptyMessage })
        #expect(old == "old")
        #expect(new?.contains("计算失败") == true)
    }

    @Test(arguments: [true, false])
    func cancellationSuppressesLateResult(slowLegacy: Bool) async {
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (events, published) = AsyncStream<String>.makeStream()
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(2))
            release.finish()
        }
        defer { watchdog.cancel() }
        let task = Task {
            await Results.compare(legacy: {
                if slowLegacy { for await _ in gate {} }
                return Results(looks: [], emptyMessage: "old")
            }, shadow: {
                if !slowLegacy { for await _ in gate {} }
                return Results(looks: [], emptyMessage: "new")
            }, showLegacy: { published.yield($0.emptyMessage) },
               showShadow: { published.yield($0.emptyMessage) })
            published.finish()
        }
        var iterator = events.makeAsyncIterator()
        let first = await iterator.next()
        task.cancel()
        release.finish()
        await task.value
        let last = await iterator.next()
        #expect(first == (slowLegacy ? "new" : "old"))
        #expect(last == nil)
    }
}
#endif
