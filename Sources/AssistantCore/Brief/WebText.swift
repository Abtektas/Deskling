import Foundation

extension StringProtocol {
    /// For text from strangers. One `Character` can hold any number of combining marks, so counting characters limits nothing.
    func limited(to scalars: Int) -> String { String(String.UnicodeScalarView(unicodeScalars.prefix(scalars))) }
}

/// Turns downloaded text into plain text.
enum WebText {
    static func decoded(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        let data = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        // A page can be cut off inside a character. Text in another encoding is practically never valid UTF-8.
        for cut in 0...3 { if let text = String(data: data.dropLast(cut), encoding: .utf8) { return text } }
        let start = String(decoding: data.prefix(1_024), as: UTF8.self)
        let name = start.firstMatch(of: #/(?i)(?:encoding|charset)\s*=\s*["']?([a-z0-9_-]+)/#)?.1.lowercased() ?? ""
        // As in browsers, "Latin 1" means Windows-1252, which has the same letters and more punctuation.
        if ["", "utf-8", "iso-8859-1", "us-ascii"].contains(name) { return String(data: data, encoding: .windowsCP1252) }
        let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String(data: data, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding)))
    }

    /// The summary that a page gives for itself: og:description, or else the description.
    static func pageSummary(in html: String) -> String? {
        var found: [String: String] = [:]
        var rest = html[...]
        for _ in 0..<200 {
            guard let start = rest.range(of: "<meta", options: .caseInsensitive) else { break }
            rest = rest[start.upperBound...]
            var fields: [String: String] = [:]
            // Reads attributes one by one, so ">" inside quotes does not end the tag.
            var tag = rest.limited(to: 4_000)[...]
            while let match = tag.prefixMatch(of: #/[\s\/]*([a-zA-Z][\w:.-]*)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/#) {
                fields[match.1.lowercased()] = String(match.2 ?? match.3 ?? match.4 ?? "")
                tag = tag[match.range.upperBound...]
            }
            if let name = (fields["property"] ?? fields["name"])?.lowercased(), let content = fields["content"], found[name] == nil {
                found[name] = plain(content)
            }
        }
        return ["og:description", "description"].lazy.compactMap { found[$0] }.first { !$0.isEmpty }
    }

    /// The text to show under a title, or nil when it is empty or only repeats the title.
    static func shown(_ text: String, title: String, limit: Int = 600) -> String? {
        let letters = { (text: Substring) in text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let lines = text.split(separator: "\n").filter { !letters($0).isEmpty && letters($0) != letters(title[...]) }
        let text = lines.joined(separator: "\n")
        let start = text.limited(to: limit)
        if start == text { return text.isEmpty ? nil : text }
        let cut = start.lastIndex(where: \.isWhitespace).map { start[..<$0] } ?? start[...]
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: ",;:–—- \n")) + "…"
    }

    /// Removes markup without a browser engine, which could load images and run scripts.
    static func plain(_ html: String) -> String {
        // In HTML a line break in the file is only a space. Tags make the paragraphs.
        cleaned(unescaped(withoutTags(html.split(whereSeparator: \.isNewline).joined(separator: " "))))
    }

    private static let blocks: Set<String> = ["p", "br", "div", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"]

    /// One pass that never goes back, so the time grows only with the length. Works on bytes: all markup is ASCII.
    /// As in a browser, a comment or script that never ends hides the rest.
    private static func withoutTags(_ html: String) -> String {
        let bytes = Array(html.utf8)
        var kept: [UInt8] = [], next = 0
        func lower(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }
        func find(_ text: String, from start: Int) -> Int? {
            let text = Array(text.utf8)
            guard start + text.count <= bytes.count else { return nil }
            return (start...bytes.count - text.count).first { at in text.indices.allSatisfy { lower(bytes[at + $0]) == text[$0] } }
        }
        while let open = bytes[next...].firstIndex(of: UInt8(ascii: "<")) {
            kept += bytes[next..<open]
            if bytes[open...].starts(with: Array("<!--".utf8)) {
                guard let end = find("-->", from: open + 4) else { return String(decoding: kept, as: UTF8.self) }
                kept.append(UInt8(ascii: " "))
                next = end + 3
                continue
            }
            guard let close = bytes[open...].firstIndex(of: UInt8(ascii: ">")) else {
                next = open
                break
            }
            let isEnd = bytes[open + 1] == UInt8(ascii: "/")
            let name = String(decoding: bytes[(open + (isEnd ? 2 : 1))...].prefix(11).map(lower).prefix { (97...122).contains($0) || (48...57).contains($0) }, as: UTF8.self)
            next = close + 1
            if !isEnd && ["script", "style"].contains(name) {
                guard let end = find("</" + name, from: next), let last = bytes[end...].firstIndex(of: UInt8(ascii: ">")) else {
                    return String(decoding: kept, as: UTF8.self)
                }
                kept.append(UInt8(ascii: " "))
                next = last + 1
            } else if blocks.contains(name) { kept.append(UInt8(ascii: "\n")) }
        }
        return String(decoding: kept + bytes[next...], as: UTF8.self)
    }

    /// Without hidden and text-direction characters, piled marks, extra spaces and empty lines.
    static func cleaned(_ text: String) -> String {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator, .privateUse]
        let lines = text.split(whereSeparator: \.isNewline).map { line in
            String(String.UnicodeScalarView(line.unicodeScalars.map { $0 == "\t" ? " " : $0 }
                .filter { !hidden.contains($0.properties.generalCategory) }))
                .withoutPiledMarks.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
            .replacingOccurrences(of: "\\s*Continue reading(\\.{3}|…)?$", with: "", options: .regularExpression)
    }

    /// The names of the characters 160 to 255, in order.
    private static let latin = """
        nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute
        micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring
        AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml
        times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil
        egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash
        ugrave uacute ucirc uuml yacute thorn yuml
        """
    private static let named: [String: String] = {
        var named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—", "lsquo": "‘",
                     "rsquo": "’", "ldquo": "“", "rdquo": "”", "bdquo": "„", "hellip": "…", "bull": "•", "euro": "€", "trade": "™"]
        for (index, name) in latin.split(whereSeparator: \.isWhitespace).enumerated() {
            named[String(name)] = String(UnicodeScalar(UInt8(160 + index)))
        }
        return named
    }()

    /// One pass, so "&amp;lt;" stays the text "&lt;".
    private static func unescaped(_ text: String) -> String {
        text.replacing(#/&(#x[0-9a-fA-F]{1,6}|#[0-9]{1,7}|[A-Za-z][A-Za-z0-9]{1,7});/#) { match in
            let name = match.1
            if name.hasPrefix("#") {
                let isHex = name.hasPrefix("#x")
                let value = UInt32(name.dropFirst(isHex ? 2 : 1), radix: isHex ? 16 : 10)
                return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            }
            return named[String(name)] ?? String(match.0)
        }
    }

    static func date(_ text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let date = (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
