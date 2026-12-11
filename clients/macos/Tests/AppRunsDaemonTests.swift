// Swift Testing coverage for DaemonController.appRuns: the app starts the
// daemon itself only with no LaunchAgent, a built venv and a local address.

import Foundation
import Testing
@testable import VoiceSay

@MainActor
@Suite("App runs the daemon")
struct AppRunsDaemonTests {
    let python = URL(fileURLWithPath: "/repo/daemon/.venv/bin/python")
    let local = URL(string: "http://127.0.0.1:8890")!

    @Test("runs it with no LaunchAgent, a built venv and a local address")
    func runsLocalDaemon() {
        #expect(DaemonController.appRuns(agentInstalled: false, python: python, url: local))
    }

    @Test("leaves it to launchd when the LaunchAgent is installed")
    func agentWins() {
        #expect(!DaemonController.appRuns(agentInstalled: true, python: python, url: local))
    }

    @Test("does not run it before make setup built the venv")
    func needsVenv() {
        #expect(!DaemonController.appRuns(agentInstalled: false, python: nil, url: local))
    }

    @Test("does not run it for a daemon on another machine")
    func needsLocalAddress() {
        let remote = URL(string: "http://studio.local:8890")!
        #expect(!DaemonController.appRuns(agentInstalled: false, python: python, url: remote))
    }
}

@MainActor
@Suite("LaunchAgent serves this app")
struct AgentServesTests {
    let root = URL(fileURLWithPath: "/opt/src/voice-say")

    @Test("an agent running this repo's daemon serves the app")
    func sameRepo() {
        #expect(DaemonController.agentServes(repoRoot: root, paths: ["/opt/src/voice-say/daemon"]))
    }

    @Test("an agent running another clone does not")
    func otherClone() {
        #expect(!DaemonController.agentServes(repoRoot: root, paths: ["/opt/src/voice-say-old/daemon"]))
    }

    @Test("an app built without the repo stamp keeps any installed agent")
    func unstampedApp() {
        #expect(DaemonController.agentServes(repoRoot: nil, paths: []))
    }

    @Test("an agent with no working directory is matched by its program")
    func programOnly() {
        #expect(DaemonController.agentServes(repoRoot: root, paths: ["/opt/src/voice-say/daemon/.venv/bin/python"]))
    }

    @Test("/tmp and /private/tmp name the same repo")
    func symlinkedRoot() {
        let tmpRoot = URL(fileURLWithPath: "/tmp")
        #expect(DaemonController.agentServes(repoRoot: tmpRoot, paths: ["/private/tmp/voice-say/daemon"]))
    }
}
