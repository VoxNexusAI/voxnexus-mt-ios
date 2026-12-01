import Foundation

/// `enum voxnexus_mt_status` of voxnexus-mt.h.
public enum Status {
    public static let ok: Int32 = 0
    public static let invalidArgument: Int32 = 1
    public static let modelLoad: Int32 = 2
    public static let modelUnsupported: Int32 = 3
    public static let language: Int32 = 4
    public static let inputTooLong: Int32 = 5
    public static let inference: Int32 = 6
    public static let cancelled: Int32 = 7
}

/// A failed engine call; `status` is one of the `Status` values.
public struct VoxNexusMtError: Error, Equatable, CustomStringConvertible, Sendable {
    public let status: Int32
    public let message: String

    public init(status: Int32, message: String) {
        self.status = status
        self.message = message
    }

    public var description: String { message }
}

/// Raw result of one engine call.
public struct NativeResult: Equatable, Sendable {
    public var text: String
    public var nInputTokens: Int
    public var nOutputTokens: Int
    public var truncated: Bool
    public var cancelled: Bool
    public var encodeMs: Double
    public var firstTokenMs: Double
    public var decodeMs: Double
    public var totalMs: Double

    public init(
        text: String, nInputTokens: Int, nOutputTokens: Int, truncated: Bool, cancelled: Bool,
        encodeMs: Double, firstTokenMs: Double, decodeMs: Double, totalMs: Double
    ) {
        self.text = text
        self.nInputTokens = nInputTokens
        self.nOutputTokens = nOutputTokens
        self.truncated = truncated
        self.cancelled = cancelled
        self.encodeMs = encodeMs
        self.firstTokenMs = firstTokenMs
        self.decodeMs = decodeMs
        self.totalMs = totalMs
    }
}

/// What `Translator` needs from an engine; the real one is `NativeBackend` (VoxNexusMTEngine), tests use a fake.
public protocol TranslationBackend: AnyObject {
    var languages: [String] { get }

    /// Blocks until done; throws `VoxNexusMtError`. `onPartial` receives the translation so far and returns false to
    /// stop; a stopped call returns its partial text with `cancelled` set.
    func translate(_ text: String, source: String, target: String, onPartial: ((String) -> Bool)?) throws -> NativeResult

    /// Stops the running call, from any thread.
    func cancel()

    func close()
}

/// A Bool that several threads may read and set.
public final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    public init() {}

    public var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    public func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

/// Runs `work` on `queue` and waits for it without blocking the caller's thread.
public func perform<T>(on queue: DispatchQueue, _ work: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<T, Error>) in
        queue.async {
            do {
                cont.resume(returning: try work())
            } catch {
                cont.resume(throwing: error)
            }
        }
    }
}
