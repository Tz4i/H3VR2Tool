import Foundation

struct CmdResult {
    var status: Int32
    var out: Data
    var err: String
    var timedOut = false

    var ok: Bool { status == 0 && !timedOut }
    var text: String { String(decoding: out, as: UTF8.self) }
    /// stdout + stderr, trimmed, for logging and error messages.
    var combined: String {
        let parts = [text, err].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.joined(separator: "\n")
    }
}

enum Shell {
    /// Runs a process off the main thread. stdout/stderr are drained concurrently so large output can't deadlock.
    static func run(_ exe: String, _ args: [String], stdin: Data? = nil, timeout: Double = 30) async -> CmdResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: runSync(exe, args, stdin: stdin, timeout: timeout))
            }
        }
    }

    static func runSync(_ exe: String, _ args: [String], stdin: Data? = nil, timeout: Double = 30) -> CmdResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        let inPipe: Pipe? = stdin == nil ? nil : Pipe()
        if let inPipe { p.standardInput = inPipe } else { p.standardInput = FileHandle.nullDevice }

        do { try p.run() } catch {
            return CmdResult(status: -1, out: Data(), err: "Couldn't start \(exe): \(error.localizedDescription)")
        }

        final class Box: @unchecked Sendable { var out = Data(); var err = Data(); var timedOut = false }
        let box = Box()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { box.out = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { box.err = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        if let inPipe, let stdin {
            DispatchQueue.global().async {
                inPipe.fileHandleForWriting.write(stdin)
                try? inPipe.fileHandleForWriting.close()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if p.isRunning { box.timedOut = true; p.terminate() }
        }
        group.wait()
        p.waitUntilExit()
        return CmdResult(status: p.terminationStatus, out: box.out,
                         err: String(decoding: box.err, as: UTF8.self) + (box.timedOut ? "\n(timed out after \(Int(timeout))s)" : ""),
                         timedOut: box.timedOut)
    }
}

enum GzipJSON {
    enum CodecError: LocalizedError {
        case notGzip, gunzipFailed(String), gzipFailed(String), badJSON(String)
        var errorDescription: String? {
            switch self {
            case .notGzip: return "File isn't gzip data"
            case .gunzipFailed(let s): return "gunzip failed: \(s)"
            case .gzipFailed(let s): return "gzip failed: \(s)"
            case .badJSON(let s): return "Bad JSON: \(s)"
            }
        }
    }

    static func decode(_ gz: Data) throws -> [String: Any] {
        guard gz.count > 2, gz[gz.startIndex] == 0x1f, gz[gz.startIndex + 1] == 0x8b else { throw CodecError.notGzip }
        let r = Shell.runSync("/usr/bin/gzip", ["-dc"], stdin: gz)
        guard r.ok else { throw CodecError.gunzipFailed(r.err) }
        do {
            guard let obj = try JSONSerialization.jsonObject(with: r.out) as? [String: Any] else {
                throw CodecError.badJSON("top level isn't an object")
            }
            return obj
        } catch let e as CodecError { throw e } catch { throw CodecError.badJSON(error.localizedDescription) }
    }

    /// Compact JSON with unescaped slashes (keys look like extref://footlong.base/...), gzip -9.
    static func encode(_ obj: [String: Any]) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes])
        let r = Shell.runSync("/usr/bin/gzip", ["-9", "-c", "-n"], stdin: json)
        guard r.ok, r.out.count > 2 else { throw CodecError.gzipFailed(r.err) }
        return r.out
    }

    static func pretty(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "\(obj)" }
        return String(decoding: d, as: UTF8.self)
    }
}
