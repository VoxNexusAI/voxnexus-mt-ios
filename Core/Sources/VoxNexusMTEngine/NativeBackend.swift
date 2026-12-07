import CVoxNexusMT
import Foundation
import VoxNexusMTCore

/// The voxnexus-mt C library (Engine/voxnexus-mt.cpp/tools/voxnexus-mt/voxnexus-mt.h) as an `EngineFactory`.
public struct NativeEngine: EngineFactory {
    /// The CPU features the engine is compiled for: scripts/build-engine.sh builds it for armv8.2-a with dotprod
    /// and fp16 (every iPhone that runs iOS 26, every Mac with Apple silicon) for the apps, which compile this file
    /// themselves; the host build of the package tests uses the build machine's own.
    public let cpuVariant: String

    public init() {
        #if SWIFT_PACKAGE
        cpuVariant = "host"
        #else
        cpuVariant = "arm64 dotprod+fp16"
        #endif
    }

    public var version: String { String(cString: voxnexus_mt_version()) }

    public func open(modelPath: String) throws -> TranslationBackend {
        try NativeBackend.open(modelPath: modelPath)
    }
}

/// One loaded model in the engine. `translate` blocks; call it, `open` and `close` on the engine queue. `cancel`
/// may be called from any thread.
public final class NativeBackend: TranslationBackend, @unchecked Sendable {
    private let ctx: OpaquePointer
    public let languages: [String]

    private init(ctx: OpaquePointer) {
        self.ctx = ctx
        let n = voxnexus_mt_n_languages(ctx)
        languages = (0..<max(n, 0)).compactMap { i in voxnexus_mt_language_code(ctx, i).map { String(cString: $0) } }
    }

    /// Loads a model. The engine chooses the threads for this phone.
    public static func open(modelPath: String) throws -> NativeBackend {
        voxnexus_mt_set_log_level(VOXNEXUS_MT_LOG_WARN)
        var params = voxnexus_mt_default_params()
        params.n_threads = 0
        params.n_threads_batch = 0
        var ctx: OpaquePointer?
        let status = voxnexus_mt_init(modelPath, &params, &ctx)
        guard status == VOXNEXUS_MT_OK, let ctx else { throw lastError(status) }
        return NativeBackend(ctx: ctx)
    }

    /// Streams into `onPartial`, which receives the whole translation so far and returns false to stop. A stopped
    /// call is not an error: it returns the text streamed until then, with `cancelled` set.
    public func translate(_ text: String, source: String, target: String,
                          onPartial: ((String) -> Bool)?) throws -> NativeResult {
        let stream = Stream(onPartial: onPartial)
        var res = voxnexus_mt_result()
        defer { voxnexus_mt_result_free(&res) }
        let status = withExtendedLifetime(stream) {
            voxnexus_mt_translate_stream(ctx, text, source, target, { text, userData in
                guard let text, let userData else { return true }
                let stream = Unmanaged<Stream>.fromOpaque(userData).takeUnretainedValue()
                let partial = String(cString: text)
                stream.last = partial
                return stream.onPartial?(partial) ?? true
            }, Unmanaged.passUnretained(stream).toOpaque(), &res)
        }
        let cancelled = status == VOXNEXUS_MT_ERROR_CANCELLED
        guard status == VOXNEXUS_MT_OK || cancelled else { throw Self.lastError(status) }
        return NativeResult(
            text: cancelled ? stream.last : res.text.map { String(cString: $0) } ?? "",
            nInputTokens: Int(res.n_input_tokens),
            nOutputTokens: Int(res.n_output_tokens),
            truncated: res.truncated,
            cancelled: cancelled,
            encodeMs: res.t_encode_ms,
            firstTokenMs: res.t_first_token_ms,
            decodeMs: res.t_decode_ms,
            totalMs: res.t_total_ms
        )
    }

    public func cancel() { voxnexus_mt_cancel(ctx) }

    public func close() { voxnexus_mt_free(ctx) }

    private final class Stream {
        let onPartial: ((String) -> Bool)?
        var last = ""

        init(onPartial: ((String) -> Bool)?) { self.onPartial = onPartial }
    }

    /// The error of the call that just failed; the library keeps the last error per thread, so this runs right
    /// after the call, on the same thread.
    private static func lastError(_ status: voxnexus_mt_status) -> VoxNexusMtError {
        var message = String(cString: voxnexus_mt_status_str(status))
        if let detail = voxnexus_mt_last_error(), detail.pointee != 0 {
            message += ": " + String(cString: detail)
        }
        return VoxNexusMtError(status: Int32(status.rawValue), message: message)
    }
}
