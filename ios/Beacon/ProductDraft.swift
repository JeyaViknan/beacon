import Foundation

/// The Add/Edit form's state, with the same rules as the API's ProductInput (HANDOVER §3.3),
/// so mistakes show up before saving. Only the link is required.
struct ProductDraft: Equatable {
    enum Field: Hashable {
        case checkUrl, name, note, expectedStatus, keyword, timeoutMs, latencyWarnMs, sloTarget, liveUrl, githubUrl, stack, sortOrder
    }

    var checkUrl = ""
    var name = ""
    var kind = Kind.personal
    var note = ""
    var method = "GET"
    var expectedStatus = "200-399"
    var keyword = ""
    var timeoutMs = 10_000
    var intervalMin = 1
    var latencyWarnMs = 2_000
    var openAfter = 2
    var resolveAfter = 2
    var sloTarget = 99.5
    var liveUrl = ""
    var githubUrl = ""
    var stack = ""
    var sortOrder = 100

    init() {}

    init(_ p: Product) {
        checkUrl = p.checkUrl
        name = p.name
        kind = p.kind
        note = p.note
        method = p.method
        expectedStatus = p.expectedStatus
        keyword = p.keyword ?? ""
        timeoutMs = p.timeoutMs
        intervalMin = p.intervalMin
        latencyWarnMs = p.latencyWarnMs
        openAfter = p.openAfter
        resolveAfter = p.resolveAfter
        sloTarget = p.sloTarget
        liveUrl = p.liveUrl ?? ""
        githubUrl = p.githubUrl ?? ""
        stack = p.stack.joined(separator: ", ")
        sortOrder = p.sortOrder
    }

    /// "myapp.vercel.app" -> "https://myapp.vercel.app"; anything with a scheme is left alone.
    static func withScheme(_ value: String) -> String {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty || v.contains("://") ? v : "https://\(v)"
    }

    /// A product added with just a link is named after its site: "https://www.nankiv.app/health" -> "nankiv.app".
    static func nameFromURL(_ value: String) -> String {
        guard let host = URLComponents(string: withScheme(value))?.host?.lowercased(), !host.isEmpty else { return "" }
        let name = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return String(name.prefix(60))
    }

    static func isHTTPURL(_ value: String) -> Bool {
        guard !value.contains(" "), let c = URLComponents(string: withScheme(value)), let host = c.host, !host.isEmpty else { return false }
        return (c.scheme == "http" || c.scheme == "https") && c.user == nil
    }

    static func splitTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",").compactMap {
            let tag = $0.trimmingCharacters(in: .whitespaces)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
            return tag
        }
    }

    static func validStatusSpec(_ spec: String) -> Bool {
        let parts = spec.replacingOccurrences(of: " ", with: "").split(separator: ",", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        return parts.allSatisfy { part in
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            guard (1...2).contains(bounds.count), bounds.allSatisfy({ $0 != nil && String($0!).count == 3 }) else { return false }
            let low = bounds[0]!, high = bounds.last!!
            return low >= 100 && low <= high && high <= 599
        }
    }

    var siteName: String { Self.nameFromURL(checkUrl) }

    /// Field -> message for everything that's wrong; empty when the draft can be saved.
    func validate() -> [Field: String] {
        var e: [Field: String] = [:]
        let link = checkUrl.trimmingCharacters(in: .whitespaces)
        if link.isEmpty {
            e[.checkUrl] = "Paste the link to check."
        } else if !Self.isHTTPURL(link) {
            e[.checkUrl] = "Use a web address like myapp.vercel.app or https://example.com/health."
        }
        if name.trimmingCharacters(in: .whitespaces).count > 60 { e[.name] = "60 characters at most." }
        if note.count > 280 { e[.note] = "280 characters at most." }
        if !Self.validStatusSpec(expectedStatus) { e[.expectedStatus] = "Use codes or ranges like 200-399 or 200,301." }
        if keyword.count > 200 { e[.keyword] = "200 characters at most." }
        if method == "HEAD" && !keyword.trimmingCharacters(in: .whitespaces).isEmpty {
            e[.keyword] = "Keyword checks need GET: HEAD responses have no body."
        }
        if !(1_000...15_000).contains(timeoutMs) { e[.timeoutMs] = "Timeout is 1,000–15,000 ms." }
        if !(100...60_000).contains(latencyWarnMs) { e[.latencyWarnMs] = "Slow-over is 100–60,000 ms." }
        if !(90...99.99).contains(sloTarget) { e[.sloTarget] = "SLO target is 90–99.99%." }
        for (field, url) in [(Field.liveUrl, liveUrl), (.githubUrl, githubUrl)] where !url.isEmpty && !Self.isHTTPURL(url) {
            e[field] = "Use a full web address."
        }
        let tags = Self.splitTags(stack)
        if tags.count > 8 || tags.contains(where: { $0.count > 30 }) { e[.stack] = "Up to 8 tags, 30 characters each." }
        if !(0...99_999).contains(sortOrder) { e[.sortOrder] = "Sort order is 0–99,999." }
        return e
    }

    /// The API body: name from the site when blank, https:// added, blanks as nulls.
    var input: ProductInput {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        return ProductInput(
            name: trimmedName.isEmpty ? siteName : trimmedName,
            kind: kind,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            checkUrl: Self.withScheme(checkUrl),
            method: method,
            expectedStatus: expectedStatus.replacingOccurrences(of: " ", with: ""),
            keyword: kw.isEmpty ? nil : kw,
            timeoutMs: timeoutMs,
            intervalMin: intervalMin,
            latencyWarnMs: latencyWarnMs,
            openAfter: openAfter,
            resolveAfter: resolveAfter,
            sloTarget: sloTarget,
            liveUrl: liveUrl.isEmpty ? nil : Self.withScheme(liveUrl),
            githubUrl: githubUrl.isEmpty ? nil : Self.withScheme(githubUrl),
            stack: Self.splitTags(stack),
            sortOrder: sortOrder)
    }
}
