// Swift Testing coverage for DaemonController.startHint: with a daemonURL
// override the hint points at that URL, not at starting a local daemon.

import Foundation
import Testing
@testable import VoiceSay

@MainActor
@Suite("Daemon start hint", .serialized)
struct DaemonStartHintTests {
    @Test("a daemonURL override names the URL instead of telling to start a local daemon")
    func overrideNamesTheURL() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: DefaultsKeys.baseURLOverride)
        defaults.set("localhost:8890", forKey: DefaultsKeys.baseURLOverride)
        defer { defaults.set(previous, forKey: DefaultsKeys.baseURLOverride) }
        #expect(DaemonController.startHint.contains("localhost:8890"))
        #expect(!DaemonController.startHint.contains("make run"))
    }
}
