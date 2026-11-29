// Swift Testing coverage for the transcript scroll widget pure logic.
//
// Transcript scroll widget visibility rule. Pure function:
// TranscriptScreen.jumpToProgressVisible — `nonisolated static`, so no SwiftUI
// host or live player is needed.

import Foundation
import Testing
@testable import VoiceSay

// MARK: - SAY-07: Widget visibility rules

@Suite("ScrollWidget — visibility rules")
struct ScrollWidgetVisibilityTests {

    // jump-to-playhead button (#6)

    @Test("jump-to-playhead hidden when there is no live read position")
    func jumpHiddenWhenIdle() {
        #expect(TranscriptScreen.jumpToProgressVisible(isStreaming: false, activeId: -1) == false)
    }

    @Test("jump-to-playhead visible when a read position exists")
    func jumpVisibleWithPosition() {
        #expect(TranscriptScreen.jumpToProgressVisible(isStreaming: false, activeId: 3) == true)
    }

    @Test("jump-to-playhead hidden during a streaming read")
    func jumpHiddenWhenStreaming() {
        #expect(TranscriptScreen.jumpToProgressVisible(isStreaming: true, activeId: 3) == false)
    }
}
