import Foundation
import Testing

@testable import Beacon

@MainActor
struct DecodingTests {
    @Test func decodesAProductSummaryFromTheAPI() throws {
        let json = #"""
            {"id":"01J","name":"Nankiv","kind":"personal","note":"","status":"DOWN","statusSince":"2026-10-24T06:33:34Z",
             "enabled":true,"lastCheckAt":"2026-10-24T06:40:00.123Z","lastLatencyMs":812,"lastHttpCode":502,
             "lastError":"HTTP 502","sortOrder":100,"liveUrl":null,"openIncident":true,"uptime30d":99.41,
             "strip24h":[1,null,0.97]}
            """#
        let p = try API.decoder.decode(ProductSummary.self, from: Data(json.utf8))
        #expect(p.status == .down)
        #expect(p.strip24h == [1, nil, 0.97])
        #expect(p.lastCheckAt != nil)  // fractional seconds parse too
        #expect(p.status.label == "Down" && p.status.symbol == "xmark.circle.fill")
    }

    @Test func sortsDownFirstThenByOrderAndName() {
        func p(_ name: String, _ status: Status, order: Int = 100) -> ProductSummary {
            ProductSummary(
                id: name, name: name, kind: .personal, note: "", status: status, statusSince: nil, enabled: true,
                lastCheckAt: nil, lastLatencyMs: nil, lastHttpCode: nil, lastError: nil, sortOrder: order, liveUrl: nil,
                openIncident: false, uptime30d: nil, strip24h: [])
        }
        let sorted = [p("b", .up), p("a", .up), p("x", .paused), p("d", .down), p("s", .degraded), p("first", .up, order: 1)]
            .sortedForStatus()
        #expect(sorted.map(\.name) == ["d", "s", "first", "a", "b", "x"])
    }
}

@MainActor
struct DraftTests {
    @Test func aLinkAloneIsEnoughAndNamesTheProduct() {
        var draft = ProductDraft()
        draft.checkUrl = " www.myapp.vercel.app/health "
        #expect(draft.validate().isEmpty)
        #expect(draft.input.name == "myapp.vercel.app")
        #expect(draft.input.checkUrl == "https://www.myapp.vercel.app/health")
        #expect(draft.input.keyword == nil)
    }

    @Test(arguments: ["", "ftp://example.com", "not a site", "https://user:pw@example.com"])
    func rejectsBadLinks(_ link: String) {
        var draft = ProductDraft()
        draft.checkUrl = link
        #expect(draft.validate()[.checkUrl] != nil)
    }

    @Test func checksTheSameRulesAsTheAPI() {
        var draft = ProductDraft()
        draft.checkUrl = "example.com"
        draft.method = "HEAD"
        draft.keyword = "Welcome"
        draft.expectedStatus = "399-200"
        draft.sloTarget = 100
        draft.stack = "a,b,c,d,e,f,g,h,i"
        let errors = draft.validate()
        #expect(Set(errors.keys) == [.keyword, .expectedStatus, .sloTarget, .stack])
    }

    @Test func acceptsStatusListsAndRanges() {
        #expect(ProductDraft.validStatusSpec("200, 301-302"))
        #expect(!ProductDraft.validStatusSpec("2xx"))
    }

    @Test func editsSendExplicitNullsSoFieldsCanBeCleared() throws {
        var draft = ProductDraft()
        draft.checkUrl = "example.com"
        let body = try JSONSerialization.jsonObject(with: API.encoder.encode(draft.input)) as? [String: Any]
        #expect(body?["keyword"] is NSNull)
        #expect(body?["liveUrl"] is NSNull)
    }
}

@MainActor
struct FormatTests {
    @Test func latencyAndUptime() {
        #expect(Format.latency(312) == "312 ms")
        #expect(Format.latency(3400) == "3.4 s")
        #expect(Format.latency(nil) == "—")
        #expect(Format.uptime(99.941) == "99.94%")
    }

    @Test func durations() {
        #expect(Format.duration(45) == "45s")
        #expect(Format.duration(8040) == "2h 14m")
        #expect(Format.duration(3 * 86_400 + 4 * 3600) == "3d 4h")
    }

    @Test func showsTimesInIST() throws {
        let date = try #require(parseISODate("2026-10-24T06:33:34Z"))
        #expect(Format.dateTime(date) == "24 Oct, 12:03 IST")
    }
}
