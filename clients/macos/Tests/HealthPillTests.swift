import Testing
@testable import VoiceSay

@Suite("Header pill re-check")
struct HealthPillTests {
    @Test func upWaitsTheFullInterval() {
        #expect(HealthMonitor.pillWait(after: .up, interval: 10) == 10)
    }

    @Test func notUpRechecksEverySecond() {
        #expect(HealthMonitor.pillWait(after: .down, interval: 10) == 1)
        #expect(HealthMonitor.pillWait(after: .unknown, interval: 10) == 1)
    }

    @Test func pillIsGreenOnlyWithHealthAndStream() {
        #expect(DaemonPill.from(streamConnected: true, health: .up) == .up)
        #expect(DaemonPill.from(streamConnected: false, health: .up) == .starting)
    }

    @Test func pillIsRedOnlyWhenHealthSaysDown() {
        #expect(DaemonPill.from(streamConnected: false, health: .unknown) == .starting)
        #expect(DaemonPill.from(streamConnected: false, health: .down) == .down)
        #expect(DaemonPill.from(streamConnected: true, health: .down) == .down)
    }
}
