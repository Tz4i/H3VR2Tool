import Foundation

/// One JSON value and its exact byte range in the original text.
/// Used to change single values (a mag's round list, an ammo box count) or cut out items
/// without re-serializing anything else (see CLAUDE.md rule 4).
final class JSpan {
    enum Kind { case object, array, string, number, literal }
    let kind: Kind
    let range: Range<Int>          // the value's bytes, brackets and quotes included
    var keys: [String] = []        // object keys, in order
    var children: [JSpan] = []     // object values (parallel to keys) or array elements

    init(kind: Kind, range: Range<Int>) { self.kind = kind; self.range = range }

    subscript(key: String) -> JSpan? {
        guard kind == .object, let i = keys.firstIndex(of: key) else { return nil }
        return children[i]
    }
    subscript(i: Int) -> JSpan? {
        guard kind == .array, children.indices.contains(i) else { return nil }
        return children[i]
    }
    /// Follows a path of keys (String) and indices (Int).
    func at(_ path: [Any]) -> JSpan? {
        var cur: JSpan? = self
        for p in path {
            if let k = p as? String { cur = cur?[k] } else if let i = p as? Int { cur = cur?[i] } else { return nil }
        }
        return cur
    }
}

/// A replacement of `range` in the original bytes with `text` (an empty range inserts).
struct ByteEdit {
    let range: Range<Int>
    let text: [UInt8]
    init(_ range: Range<Int>, _ text: String) { self.range = range; self.text = Array(text.utf8) }
    init(delete range: Range<Int>) { self.range = range; self.text = [] }
}

enum JSONSpans {
    struct ParseError: LocalizedError {
        let at: Int; let why: String
        var errorDescription: String? { "JSON scan failed at byte \(at): \(why)" }
    }

    static func parse(_ b: [UInt8]) throws -> JSpan {
        var i = 0
        func ws() { while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 } }
        func expect(_ c: UInt8) throws {
            ws(); guard i < b.count, b[i] == c else { throw ParseError(at: i, why: "expected \(Character(UnicodeScalar(c)))") }
            i += 1
        }
        /// Returns the string's range including quotes.
        func string() throws -> Range<Int> {
            let start = i
            guard b[i] == 0x22 else { throw ParseError(at: i, why: "expected string") }
            i += 1
            while i < b.count, b[i] != 0x22 { if b[i] == 0x5C { i += 1 }; i += 1 }
            guard i < b.count else { throw ParseError(at: start, why: "unterminated string") }
            i += 1
            return start..<i
        }
        func key(_ r: Range<Int>) throws -> String {
            let inner = b[(r.lowerBound + 1)..<(r.upperBound - 1)]
            if !inner.contains(0x5C) { return String(decoding: inner, as: UTF8.self) }
            guard let s = try JSONSerialization.jsonObject(with: Data(b[r]), options: .fragmentsAllowed) as? String
            else { throw ParseError(at: r.lowerBound, why: "bad key") }
            return s
        }
        func value(depth: Int) throws -> JSpan {
            guard depth < 200 else { throw ParseError(at: i, why: "nested too deeply") }
            ws()
            guard i < b.count else { throw ParseError(at: i, why: "unexpected end") }
            let start = i
            switch b[i] {
            case 0x7B: // {
                i += 1
                var keys: [String] = [], kids: [JSpan] = []
                ws()
                if i < b.count, b[i] == 0x7D { i += 1 } else {
                    while true {
                        ws()
                        keys.append(try key(try string()))
                        try expect(0x3A)
                        kids.append(try value(depth: depth + 1))
                        ws()
                        guard i < b.count else { throw ParseError(at: i, why: "unexpected end in object") }
                        if b[i] == 0x2C { i += 1; continue }
                        if b[i] == 0x7D { i += 1; break }
                        throw ParseError(at: i, why: "expected , or }")
                    }
                }
                let s = JSpan(kind: .object, range: start..<i); s.keys = keys; s.children = kids; return s
            case 0x5B: // [
                i += 1
                var kids: [JSpan] = []
                ws()
                if i < b.count, b[i] == 0x5D { i += 1 } else {
                    while true {
                        kids.append(try value(depth: depth + 1))
                        ws()
                        guard i < b.count else { throw ParseError(at: i, why: "unexpected end in array") }
                        if b[i] == 0x2C { i += 1; continue }
                        if b[i] == 0x5D { i += 1; break }
                        throw ParseError(at: i, why: "expected , or ]")
                    }
                }
                let s = JSpan(kind: .array, range: start..<i); s.children = kids; return s
            case 0x22:
                return JSpan(kind: .string, range: try string())
            case 0x2D, 0x30...0x39:
                i += 1
                while i < b.count, (0x30...0x39).contains(b[i]) || b[i] == 0x2E || b[i] == 0x65 || b[i] == 0x45 || b[i] == 0x2B || b[i] == 0x2D { i += 1 }
                return JSpan(kind: .number, range: start..<i)
            default:
                for lit in ["true", "false", "null"] {
                    let u = Array(lit.utf8)
                    if i + u.count <= b.count, Array(b[i..<(i + u.count)]) == u { i += u.count; return JSpan(kind: .literal, range: start..<i) }
                }
                throw ParseError(at: i, why: "unexpected character")
            }
        }
        let root = try value(depth: 0)
        ws()
        guard i == b.count else { throw ParseError(at: i, why: "trailing data") }
        return root
    }

    /// Applies non-overlapping edits, then puts the old bytes back into the result and checks
    /// that this gives the original byte for byte (so nothing outside the edits moved).
    static func apply(_ edits: [ByteEdit], to b: [UInt8]) throws -> [UInt8] {
        let sorted = edits.sorted { ($0.range.lowerBound, $0.range.upperBound) < ($1.range.lowerBound, $1.range.upperBound) }
        var out: [UInt8] = []; out.reserveCapacity(b.count + sorted.reduce(0) { $0 + $1.text.count })
        var newRanges: [Range<Int>] = []
        var pos = 0
        for e in sorted {
            guard e.range.lowerBound >= pos, e.range.upperBound <= b.count else { throw ParseError(at: e.range.lowerBound, why: "overlapping edits") }
            out.append(contentsOf: b[pos..<e.range.lowerBound])
            let s = out.count
            out.append(contentsOf: e.text)
            newRanges.append(s..<out.count)
            pos = e.range.upperBound
        }
        out.append(contentsOf: b[pos...])

        // reconstruction check
        var back: [UInt8] = []; back.reserveCapacity(b.count)
        var q = 0
        for (e, nr) in zip(sorted, newRanges) {
            back.append(contentsOf: out[q..<nr.lowerBound])
            back.append(contentsOf: b[e.range])
            q = nr.upperBound
        }
        back.append(contentsOf: out[q...])
        guard back == b else { throw ParseError(at: 0, why: "reconstruction check failed") }
        return out
    }

    static func text(_ b: [UInt8], _ s: JSpan) -> String { String(decoding: b[s.range], as: UTF8.self) }
}
