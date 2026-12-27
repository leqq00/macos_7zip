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
