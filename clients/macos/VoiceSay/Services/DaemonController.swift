// DaemonController — start, stop, or restart the voice-say daemon: through
// /bin/launchctl when the LaunchAgent is installed, else as a child process
// of the app itself (the app-run daemon), so a fresh `make app` install needs
// no terminal to start the service.
//
// LaunchAgent path: shell out to /bin/launchctl to start, stop, or
// restart the voice-say LaunchAgent. The daemon has KeepAlive=true in its
// plist, so "stopping" via `kill` would just respawn it — `bootout` is
// what actually takes it offline.
//
// These calls never block the main actor: launchctl runs off-main, the
// app-run daemon's waits are async sleeps, and the @Observable `lastAction`
// field carries the human-readable result back so the UI can show a toast/badge.
//
// Why not go through the daemon itself: the daemon is what we're starting
// and stopping. It can't unload itself reliably, and we need a path that
// works when the daemon is already down (to start it).

import Foundation
import Observation

@MainActor
@Observable
final class DaemonController {
    private(set) var lastAction: ServiceOutcome = .idle

    static let serviceLabel = "local.voicesay.daemon"
    static var serviceTarget: String { "gui/\(getuid())/\(serviceLabel)" }
    static var plistPath: String {
        NSHomeDirectory() + "/Library/LaunchAgents/\(serviceLabel).plist"
    }
    static var domainTarget: String { "gui/\(getuid())" }

    /// True when the LaunchAgent these controls drive is installed and runs
    /// the daemon of the repo this app was built from. The documented install
    /// has no LaunchAgent, and then the app runs the daemon itself.
    static var agentInstalled: Bool {
        guard let plist = NSDictionary(contentsOfFile: plistPath) else { return false }
        let program = (plist["ProgramArguments"] as? [String])?.first
        return agentServes(repoRoot: repoRoot,
                           paths: [plist["WorkingDirectory"] as? String, program].compactMap { $0 })
    }

    /// An agent serves this app when its working directory or program lies in
    /// this app's repo, or when the app has no stamped repo (built before the
    /// stamp existed). Symlinks are resolved on both sides (/tmp is /private/tmp).
    static func agentServes(repoRoot: URL?, paths: [String]) -> Bool {
        guard let repoRoot else { return true }
        let root = canonicalPath(repoRoot.path)
        return paths.contains { raw in
            let path = canonicalPath(raw)
            return path == root || path.hasPrefix(root + "/")
        }
    }

    /// Symlinks resolved and a leading /private dropped. Foundation drops it
    /// only for paths that exist, so a missing path would compare apart.
    private static func canonicalPath(_ raw: String) -> String {
        let path = URL(fileURLWithPath: raw).resolvingSymlinksInPath().path
        return path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
    }

    /// Info.plist key build-app.sh stamps with the repo the app was built from.
    static let repoRootKey = "VSRepoRoot"

    /// The repo `make app` built this app from.
    static var repoRoot: URL? {
        (Bundle.main.object(forInfoDictionaryKey: repoRootKey) as? String).map { URL(fileURLWithPath: $0) }
    }

    /// The daemon venv's Python in that repo, once `make setup` has built it.
    static var daemonPython: URL? {
        guard let python = repoRoot?.appending(path: "daemon/.venv/bin/python"),
              FileManager.default.isExecutableFile(atPath: python.path) else { return nil }
        return python
    }

    /// True when the app itself runs the daemon: no LaunchAgent manages it,
    /// `make setup` built the daemon venv, and the daemon address is on this Mac.
    static var appRunsDaemon: Bool {
        appRuns(agentInstalled: agentInstalled, python: daemonPython, url: DaemonClient.shared.baseURL)
    }

    /// Who runs the daemon, for the Services row.
    static var managerLabel: String {
        appRunsDaemon ? "run by this app" : serviceLabel
    }

    static func appRuns(agentInstalled: Bool, python: URL?, url: URL) -> Bool {
        !agentInstalled && python != nil && ["127.0.0.1", "localhost"].contains(url.host() ?? "")
    }

    /// The daemon this app started, terminated when the app quits.
    private static var child: Process?

    /// The write end of the daemon's stdin. The daemon exits when it closes,
    /// which the kernel does when the app dies by any means (crash, Force Quit),
    /// so an app-run daemon never outlives its app.
    private static var lifeline: Pipe?

    /// The daemon closes its event streams on SIGTERM and exits within a
    /// second. One still running after this (an open render POST holds
    /// aiohttp's graceful shutdown) gets SIGKILL.
    private static let shutdownGraceSeconds: TimeInterval = 5
    private static let exitPollNs: UInt64 = 50_000_000

    /// Where the app-run daemon's output goes.
    static var childLogURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/VoiceSay/daemon.log")
    }

    /// How to start the daemon, for the banners.
    static var startHint: String {
        if let override = UserDefaults.standard.string(forKey: DefaultsKeys.baseURLOverride) {
            return "check that the daemon at \(override) (voicesay.daemonURL) is running and the URL is right"
        }
        return agentInstalled || appRunsDaemon ? "start it from Settings › Services"
                                               : "start it with \"make run\" in the voice-say repo"
    }

    /// True while the daemon this app starts at launch is still coming up, so
    /// the header shows it as starting instead of down.
    private(set) static var launching = false

    /// How long a launch start may take before a silent daemon counts as down.
    /// A cold start answers in about 2 s (measured 12-11), a first start after
    /// `make setup` compiles bytecode and takes longer.
    private static let launchGraceSeconds: TimeInterval = 15
    private static let launchPollNs: UInt64 = 200_000_000

    /// On launch: start the daemon when the app runs it and nothing answers yet,
    /// then wait for it to answer.
    static func startOnLaunch() async {
        guard appRunsDaemon, child == nil else { return }
        launching = true
        defer { launching = false }
        if await probeHealthy() { return }
        if case .fail(let m) = spawnChild() {
            Log.daemon.error("daemon start failed: \(m, privacy: .public)")
            return
        }
        let grace = launchGraceSeconds, every = launchPollNs
        _ = await Task.detached {
            await ProcessRun.pollState(until: true, within: grace, everyNs: every) { await Self.probeHealthy() }
        }.value
    }

    /// `launchctl bootstrap gui/UID <plist>` — loads + runs the agent.
    /// Desired end state: daemon `/health` returns 200.
    func start() {
        if Self.appRunsDaemon {
            runChild(action: "start") { Self.spawnChild() }
            return
        }
        run(action: "start", args: ["bootstrap", Self.domainTarget, Self.plistPath],
            expectUp: true)
    }

    /// `launchctl bootout gui/UID/<label>` — unloads the agent. The
    /// KeepAlive flag in the plist is bypassed by bootout (vs `kill`
    /// which would just respawn).
    func stop() {
        if Self.appRunsDaemon {
            runChild(action: "stop", expectUp: false) { await Self.stopChild() }
            return
        }
        run(action: "stop", args: ["bootout", Self.serviceTarget],
            expectUp: false)
    }

    /// `launchctl kickstart -k gui/UID/<label>` — bounce in place. Fast
    /// and the right choice when the agent is already loaded but you
    /// want to pick up new code.
    func restart() {
        if Self.appRunsDaemon {
            runChild(action: "restart") {
                let stopped = await Self.stopChild()
                guard case .ok = stopped else { return stopped }
                return Self.spawnChild()
            }
            return
        }
        run(action: "restart", args: ["kickstart", "-k", Self.serviceTarget],
            expectUp: true, needsExitOK: true)
    }

    /// Asks the app-run daemon to stop as the app quits. No wait: the
    /// lifeline closes with the app anyway.
    static func stopChildOnQuit() { child?.terminate() }

    /// Starts `daemon/.venv/bin/python -m voice_say.http_server` (what `make run`
    /// runs) on the port the app talks to, output appended to `childLogURL`.
    private static func spawnChild() -> ProcessRun {
        if child?.isRunning == true { return .ok("") }   // a start already in flight
        guard let python = daemonPython, let root = repoRoot else { return .fail("no daemon venv: run make setup") }
        let log = childLogURL
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil)
        }
        guard let out = try? FileHandle(forWritingTo: log) else { return .fail("cannot write \(log.path)") }
        out.seekToEndOfFile()
        let proc = Process()
        proc.executableURL = python
        proc.arguments = ["-m", "voice_say.http_server"]
        proc.currentDirectoryURL = root
        var env = ProcessInfo.processInfo.environment
        env["VOICE_SAY_PORT"] = String(DaemonClient.shared.baseURL.port ?? 8890)
        env["VOICE_SAY_EXIT_WITH_PARENT"] = "1"
        proc.environment = env
        let pipe = Pipe()
        proc.standardInput = pipe
        proc.standardOutput = out
        proc.standardError = out
        do { try proc.run() } catch { return .fail("spawn failed: \(error.localizedDescription)") }
        child = proc
        lifeline = pipe
        return .ok("")
    }

    /// Terminates the daemon this app started. A daemon started some other
    /// way (`make run` in a terminal) is left alone.
    private static func stopChild() async -> ProcessRun {
        guard let proc = child, proc.isRunning else {
            child = nil
            lifeline = nil
            return .fail("this daemon was not started by the app")
        }
        proc.terminate()
        let deadline = Date().addingTimeInterval(shutdownGraceSeconds)
        while proc.isRunning && Date() < deadline { try? await Task.sleep(nanoseconds: exitPollNs) }
        if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
        while proc.isRunning { try? await Task.sleep(nanoseconds: exitPollNs) }
        child = nil
        lifeline = nil
        return .ok("")
    }

    /// The app-run daemon's start / stop / restart: do the step on the main
    /// actor (it owns `child`), then judge by `/health` as `run` does.
    private func runChild(action: String, expectUp: Bool = true,
                          _ step: @escaping @MainActor () async -> ProcessRun) {
        lastAction = .running
        Task { [self] in
            if case .fail(let m) = await step() {
                lastAction = .failed("\(action) failed: \(m)")
                return
            }
            let finalHealthy = await Task.detached {
                await ProcessRun.pollState(until: expectUp, within: 20.0, everyNs: 300_000_000) {
                    await Self.probeHealthy()
                }
            }.value
            lastAction = finalHealthy == expectUp
                ? .ok(expectUp ? "\(action) ok — daemon up" : "\(action) ok — daemon stopped")
                : .failed("\(action) timeout: see \(Self.childLogURL.path)")
        }
    }

    /// Run a launchctl invocation and report success/failure based on the
    /// *observed end state* (probe `/health` after) rather than launchctl's
    /// exit code. macOS launchctl exit codes for "already in desired state"
    /// vary across OS versions; the probe is the authoritative signal.
    /// Except for a restart (`needsExitOK`): a daemon that was up stays up
    /// when kickstart fails, so only launchctl's own status says it worked.
    ///
    /// Two timing realities the polling handles:
    ///  - After bootout, launchd can take ~2 s to release. A second
    ///    bootstrap during that window returns "Input/output error (5)".
    ///    On that exact error, we wait and retry the bootstrap once.
    ///  - After bootstrap, the python daemon takes ~3–4 s to import +
    ///    bind :8890. /health 200 is what tells us it's actually ready.
    private func run(action: String, args: [String], expectUp: Bool, needsExitOK: Bool = false) {
        lastAction = .running
        // Strong capture — DaemonController is a long-lived @Observable
        // living in the app environment (App.swift); no retain cycle
        // concern, and Swift 6 rejects `weak self` rebound across
        // `MainActor.run` boundaries.
        Task.detached { [self] in
            var lastCmd = Self.invokeLaunchctl(args: args)
            // Recover from the launchd post-bootout release race. The
            // window where bootstrap returns "Input/output error (5)"
            // can be as long as ~8 s after a bootout. Two retries of
            // 6 s each cap total wait around 12 s before we give up.
            if args.first == "bootstrap" {
                for _ in 0..<2 {
                    guard case .fail(let m) = lastCmd,
                          m.contains("Input/output error") else { break }
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    lastCmd = Self.invokeLaunchctl(args: args)
                }
            }
            // Poll /health up to ~20 s for the desired end state.
            // Bootstrap → python-up takes 3–13 s in practice (aiohttp +
            // mutagen imports under the venv's interpreter, plus opening
            // the library database on cold start). Bootout
            // → no-bind is sub-second. The loop converges either way.
            let finalHealthy = await ProcessRun.pollState(until: expectUp, within: 20.0,
                                                          everyNs: 300_000_000) {
                await Self.probeHealthy()
            }
            let finalCmd = lastCmd   // immutable snapshot for the @MainActor closure
            await MainActor.run {
                if needsExitOK, case .fail(let m) = finalCmd {
                    self.lastAction = .failed("\(action) failed: \(m)")
                } else if finalHealthy == expectUp {
                    self.lastAction = .ok(expectUp ? "\(action) ok — daemon up"
                                                   : "\(action) ok — daemon stopped")
                } else {
                    self.lastAction = .failed("\(action) timeout: \(finalCmd.detail(stillUp: finalHealthy))")
                }
            }
        }
    }

    /// One-shot health probe used by `run` to confirm end state. Goes through
    /// PortProbe.httpOK — a fresh ephemeral session (not DaemonClient.shared's
    /// pooled session) so a stale connection on a down daemon doesn't bleed
    /// in — while honoring the configured base URL, so a `voicesay.daemonURL`
    /// override is respected here too.
    nonisolated private static func probeHealthy() async -> Bool {
        await PortProbe.httpOK(url: DaemonClient.shared.baseURL.appending(path: "/health"),
                               timeout: 1.5)
    }

    /// `run` re-probes /health to decide success/failure, so launchctl's
    /// "already loaded" exit codes (which vary by macOS version) need no
    /// special-casing — ProcessRun just passes stdout/stderr + exit detail along.
    nonisolated private static func invokeLaunchctl(args: [String]) -> ProcessRun {
        ProcessRun.run(URL(fileURLWithPath: "/bin/launchctl"), args)
    }
}
