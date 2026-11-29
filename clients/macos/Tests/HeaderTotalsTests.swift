// Header totals after a full-list reconcile: a trashed render is not counted.

import Testing
@testable import VoiceSay

@MainActor
@Suite("Header totals")
struct HeaderTotalsTests {

    @Test("a snapshot's trashed row stays out of the totals")
    func snapshotExcludesTrashed() throws {
        let s = HistoryStore(connect: false)
        let json = #"""
        {"id":1,"type":"snapshot","progress":{},
         "overlays":{"gone":{"deleted":true}},
         "history":[{"ts":"kept","backend":"kokoro","text":"hello","chars":5},
                    {"ts":"gone","backend":"kokoro","text":"hello there","chars":11}]}
        """#
        s.apply(event: try TestSupport.event("snapshot", json))
        #expect(s.totalChars == 5)
    }
}
