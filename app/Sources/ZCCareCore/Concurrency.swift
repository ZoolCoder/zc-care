import Foundation
import os

/// Runs work on every item, at most `limit` at once, and hands each output
/// to `each` as it arrives, in the caller's isolation. A program per item,
/// such as spctl for each app, would otherwise all start together.
public func forEachConcurrently<Item: Sendable, Output: Sendable>(
    _ items: [Item], limit: Int = 8, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Item) async -> Output, each: (Output) -> Void
) async {
    await withTaskGroup(of: Output.self) { group in
        // A closure runs on an isolated parameter's actor only if it captures it.
        _ = isolation
        var rest = items[...]
        func startNext() {
            guard let item = rest.popFirst() else { return }
            group.addTask { await work(item) }
        }
        for _ in 0..<max(limit, 1) { startNext() }
        for await output in group {
            each(output)
            startNext()
        }
    }
}

/// Cancellation that reaches work handed to threads outside the task that
/// wants it: there, Task.isCancelled is always false. Walks check
/// `requested`, which reads both.
public final class Cancellation: @unchecked Sendable {
    @TaskLocal static var current: Cancellation?

    private let flag = OSAllocatedUnfairLock(initialState: false)
    private let parent: Cancellation?
    private let watched: (() -> Bool)?

    /// `watched` says whether the task that started the work was cancelled.
    init(parent: Cancellation? = nil, watched: (() -> Bool)? = nil) {
        self.parent = parent
        self.watched = watched
    }

    func cancel() { flag.withLock { $0 = true } }

    var isCancelled: Bool {
        flag.withLock { $0 } || watched?() == true || parent?.isCancelled == true
    }

    /// Whether the task, or the work this thread was handed for it, was cancelled.
    public static var requested: Bool { Task.isCancelled || current?.isCancelled == true }
}

/// Where long folder walks run: a few threads of their own, so a scan that
/// starts dozens of walks neither starves the cooperative pool, which has
/// one thread per core, nor makes the disk seek between all of them.
public enum Walks {
    public static let width = 4

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "dev.zoolcoder.zccare.walks"
        queue.maxConcurrentOperationCount = width
        queue.qualityOfService = .utility
        return queue
    }()

    /// Runs the blocking work on the walk threads and waits for it without
    /// holding a thread. Cancelling the waiting task cancels the work. Work
    /// run here must not wait on `run` itself: all four threads could be
    /// waiting then.
    public static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                queue.addOperation {
                    done.resume(returning: Cancellation.$current.withValue(cancellation) { work() })
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    /// Runs the work on a thread of its own, not the walk threads, and waits
    /// for it; stops waiting, with nil, once `limit` of awake time has passed
    /// or the waiting task is cancelled, and cancels the work. Work stuck in
    /// a call that never returns, such as a listing that a cloud folder's
    /// provider never answers, keeps only that thread and the ones it made.
    public static func run<T: Sendable>(within limit: Duration, _ work: @escaping @Sendable () -> T) async -> T? {
        let cancellation = Cancellation()
        let answer = FirstAnswer<T>()
        let thread = Thread {
            let value = Cancellation.$current.withValue(cancellation) { autoreleasepool { work() } }
            answer.give(value)
        }
        thread.qualityOfService = .utility
        thread.start()
        let timer = Task.detached {
            try? await Task.sleep(for: limit, clock: .suspending)
            answer.give(nil)
        }
        let value = await withTaskCancellationHandler {
            await withCheckedContinuation { answer.wait($0) }
        } onCancel: {
            answer.give(nil)
        }
        timer.cancel()
        if value == nil { cancellation.cancel() }
        return value
    }
}

/// The first value given, handed to the one waiter whether it starts
/// waiting before or after; later values are dropped.
private final class FirstAnswer<T: Sendable>: @unchecked Sendable {
    private struct State {
        var given: T??
        var waiter: CheckedContinuation<T?, Never>?
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    func give(_ value: T?) {
        let waiter = state.withLockUnchecked { state -> CheckedContinuation<T?, Never>? in
            guard state.given == nil else { return nil }
            state.given = .some(value)
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: value)
    }

    func wait(_ waiter: CheckedContinuation<T?, Never>) {
        let given = state.withLockUnchecked { state -> T?? in
            if state.given == nil { state.waiter = waiter }
            return state.given
        }
        if let given { waiter.resume(returning: given) }
    }
}

/// Transforms the items on up to `width` threads at once and returns the
/// outputs in the items' order, for blocking work such as walks and hashing
/// inside work that is already off the main thread. The threads are its
/// own: GCD sizes its pools for work that keeps a core busy, not for work
/// that waits on the disk. Items not started once the caller is cancelled
/// give nil.
public func parallelMap<Item: Sendable, Output: Sendable>(_ items: [Item], width: Int = 4,
                                                          _ transform: @escaping @Sendable (Item) -> Output) -> [Output?] {
    guard !items.isEmpty else { return [] }
    let outputs = Outputs<Output>(count: items.count)
    defer { outputs.free() }
    let next = OSAllocatedUnfairLock(initialState: 0)
    withUnsafeCurrentTask { task in
        // The task outlives the workers: this waits for all of them.
        let cancellation = Cancellation(parent: Cancellation.current, watched: task.map { task in { task.isCancelled } })
        let work: @Sendable () -> Void = {
            Cancellation.$current.withValue(cancellation) {
                while !cancellation.isCancelled {
                    let index = next.withLock { index in
                        defer { index += 1 }
                        return index
                    }
                    guard index < items.count else { return }
                    // Each item drains its own pool: a walk's names would otherwise pile up.
                    outputs.set(index, autoreleasepool { transform(items[index]) })
                }
            }
        }
        let done = DispatchGroup()
        for _ in 1..<min(max(width, 1), items.count) {
            done.enter()
            Thread.detachNewThread {
                work()
                done.leave()
            }
        }
        work()
        done.wait()
    }
    return outputs.all
}

/// One slot per item; each worker writes only the slots of the items it took.
private final class Outputs<Output>: @unchecked Sendable {
    private let slots: UnsafeMutableBufferPointer<Output?>

    init(count: Int) {
        slots = .allocate(capacity: count)
        slots.initialize(repeating: nil)
    }

    func set(_ index: Int, _ output: Output) { slots[index] = output }
    var all: [Output?] { Array(slots) }

    func free() {
        _ = slots.deinitialize()
        slots.deallocate()
    }
}
