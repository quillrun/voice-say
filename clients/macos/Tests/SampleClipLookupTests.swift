// The picker's preview clip is keyed by backend + voice: a backend's own clip
// first, then the flat per-voice clip, bundle before archive. Two backends that
// offer the same voice id must not share one clip when each has its own.

import Foundation
import Testing
@testable import VoiceSay

@Suite("Sample clip lookup")
struct SampleClipLookupTests {

    @discardableResult
    private func clip(_ root: URL, _ rel: String) throws -> URL {
        let url = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data([0]).write(to: url)
        return url
    }

    private func lookup(_ backend: String, _ voice: String, bundle: URL, archive: URL) -> String? {
        VoiceMeta.sampleURL(backend: backend, voice: voice, bundleRoot: bundle, archiveRoot: archive)?
            .standardizedFileURL.path
    }

    @Test("a backend's own clip wins over the flat clip")
    func backendClipWins() throws {
        let bundle = try TestSupport.tempDir(), archive = try TestSupport.tempDir()
        defer { try? FileManager.default.removeItem(at: bundle); try? FileManager.default.removeItem(at: archive) }
        try clip(bundle, "samples/af_heart.mp3")
        let own = try clip(bundle, "samples/kokoro/af_heart.mp3")
        #expect(lookup("kokoro", "af_heart", bundle: bundle, archive: archive) == own.standardizedFileURL.path)
    }

    @Test("a backend without its own clip falls back to the flat clip")
    func flatFallback() throws {
        let bundle = try TestSupport.tempDir(), archive = try TestSupport.tempDir()
        defer { try? FileManager.default.removeItem(at: bundle); try? FileManager.default.removeItem(at: archive) }
        let flat = try clip(bundle, "samples/af_heart.mp3")
        try clip(bundle, "samples/kokoro/af_heart.mp3")
        #expect(lookup("qwen3", "af_heart", bundle: bundle, archive: archive) == flat.standardizedFileURL.path)
    }

    @Test("a voice not bundled resolves from the archive, backend clip first")
    func archiveFallback() throws {
        let bundle = try TestSupport.tempDir(), archive = try TestSupport.tempDir()
        defer { try? FileManager.default.removeItem(at: bundle); try? FileManager.default.removeItem(at: archive) }
        let flat = try clip(archive, "_samples/af_heart.mp3")
        #expect(lookup("kokoro", "af_heart", bundle: bundle, archive: archive) == flat.standardizedFileURL.path)
        let own = try clip(archive, "_samples/kokoro/af_heart.mp3")
        #expect(lookup("kokoro", "af_heart", bundle: bundle, archive: archive) == own.standardizedFileURL.path)
    }

    @Test("no clip anywhere resolves to nil")
    func noneIsNil() throws {
        let bundle = try TestSupport.tempDir(), archive = try TestSupport.tempDir()
        defer { try? FileManager.default.removeItem(at: bundle); try? FileManager.default.removeItem(at: archive) }
        try clip(bundle, "samples/qwen3/af_heart.mp3")
        #expect(lookup("kokoro", "af_bella", bundle: bundle, archive: archive) == nil)
        #expect(VoiceMeta.sampleURL(backend: "kokoro", voice: "af_bella", bundleRoot: nil, archiveRoot: archive) == nil)
    }

    @Test("two backends with the same voice id resolve to different files")
    func sameVoiceTwoBackends() throws {
        let bundle = try TestSupport.tempDir(), archive = try TestSupport.tempDir()
        defer { try? FileManager.default.removeItem(at: bundle); try? FileManager.default.removeItem(at: archive) }
        let a = try clip(bundle, "samples/kokoro/af_heart.mp3")
        let b = try clip(bundle, "samples/qwen3/af_heart.mp3")
        let ka = lookup("kokoro", "af_heart", bundle: bundle, archive: archive)
        let kb = lookup("qwen3", "af_heart", bundle: bundle, archive: archive)
        #expect(ka == a.standardizedFileURL.path)
        #expect(kb == b.standardizedFileURL.path)
        #expect(ka != kb)
    }
}
