import Foundation

/// 在后台队列执行可能抛错的工作，完成后把结果投递回主线程。
/// 统一各处的 `DispatchQueue.global + DispatchQueue.main` 样板，保证回调线程一致。
func runInBackground<T>(qos: DispatchQoS.QoSClass = .userInitiated,
                        _ work: @escaping () throws -> T,
                        completion: @escaping (Result<T, Error>) -> Void) {
    DispatchQueue.global(qos: qos).async {
        let result = Result { try work() }
        DispatchQueue.main.async { completion(result) }
    }
}

/// 异步版本：在全局队列执行可能抛错的工作，以 `Result` 返回。
/// 调用方位于 @MainActor 时，await 之后自动回到主 Actor，避免回调嵌套。
func runInBackgroundResult<T>(qos: DispatchQoS.QoSClass = .userInitiated,
                              _ work: @escaping () throws -> T) async -> Result<T, Error> {
    // 调用方约定：work 只在后台队列执行一次，结果通过 continuation 返回当前 Actor；
    // 用 @unchecked Sendable 包装避免把非 Sendable 的返回类型强加给通用辅助函数。
    let boxed = UncheckedSendableBox(value: work)
    return await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: qos).async {
            continuation.resume(returning: Result { try boxed.value() })
        }
    }
}

/// 仅用于在明确保证线程安全的前提下，把闭包/结果跨队列传递。
private struct UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
}
