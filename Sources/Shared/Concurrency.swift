import Foundation

/// 在后台队列执行可能抛错的工作，完成后把结果投递回主线程。
/// 统一各处的 `DispatchQueue.global + 主线程` 样板；Swift 6 并发检查下要求工作与结果均可跨边界传递。
func runInBackground<T: Sendable>(qos: DispatchQoS.QoSClass = .userInitiated,
                                  _ work: @escaping @Sendable () throws -> T,
                                  completion: @escaping @MainActor @Sendable (Result<T, Error>) -> Void) {
    let boxed = UncheckedSendableBox(value: work)
    DispatchQueue.global(qos: qos).async {
        let result = Result { try boxed.value() }
        Task { @MainActor in completion(result) }
    }
}

/// 异步版本：在全局队列执行可能抛错的工作，以 `Result` 返回。
/// 调用方位于 @MainActor 时，await 之后自动回到主 Actor，避免回调嵌套。
func runInBackgroundResult<T: Sendable>(qos: DispatchQoS.QoSClass = .userInitiated,
                                        _ work: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
    // 调用方约定：work 只在后台队列执行一次，结果通过 continuation 返回当前 Actor；
    // 用 @unchecked Sendable 包装避免把非 Sendable 的闭包捕获强加给所有调用方（返回值 T 必须 Sendable）。
    let boxed = UncheckedSendableBox(value: work)
    return await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: qos).async {
            continuation.resume(returning: Result { try boxed.value() })
        }
    }
}

/// 仅用于在明确保证线程安全的前提下，把闭包/结果跨队列传递。
struct UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
}

/// 通用互斥盒：用于把局部可变状态安全地传入并发闭包（仅在必须兼容回调式 API 时使用）。
final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ value: T) { storage = value }

    func withLock<R>(_ body: (inout T) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}
