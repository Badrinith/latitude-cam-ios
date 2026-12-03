/// Runs work one at a time, in call order: each waits for the one before it, whether that one succeeded or not.
@MainActor final class OneAtATime {
    private var last: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = last
        let task = Task { @MainActor in
            await previous?.value
            return try await work()
        }
        last = Task { _ = try? await task.value }
        return try await task.value
    }
}
