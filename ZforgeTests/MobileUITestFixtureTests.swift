#if os(iOS)
import Foundation
import Testing
@testable import Zforge

/// The archives iOS UI test launches open (`--ui-open-fixture`, ZF-108). The UI tests rely on
/// them, so what they contain and that only UI test launches make them is checked here.
@MainActor
@Suite("Mobile UI test fixtures")
struct MobileUITestFixtureTests {
    @Test("Only a UI test launch that names a known fixture opens one")
    func requestedFixture() {
        #expect(MobileUITestFixture.requested(arguments: ["Zforge", "--ui-open-fixture", "sample"]) == .sample)
        #expect(MobileUITestFixture.requested(arguments: ["Zforge", "--ui-open-fixture", "encrypted"]) == .encrypted)
        #expect(MobileUITestFixture.requested(arguments: ["Zforge"]) == nil)
        #expect(MobileUITestFixture.requested(arguments: ["Zforge", "--ui-open-fixture"]) == nil)
        #expect(MobileUITestFixture.requested(arguments: ["Zforge", "--ui-open-fixture", "other"]) == nil)
    }

    @Test("Each fixture lists the same items; the encrypted one extracts only with its password",
          arguments: MobileUITestFixture.allCases)
    func fixtureContents(_ fixture: MobileUITestFixture) async throws {
        let documents = FileManager.default.temporaryDirectory
            .appendingPathComponent("MobileUITestFixtureTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: documents) }
        let engine = NativeSevenZipArchiveEngine()
        let url = try await fixture.make(with: engine, in: documents)
        #expect(url.lastPathComponent == fixture.fileName)
        let folder = documents.appendingPathComponent(MobileUITestFixture.folderName)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [fixture.fileName],
                "the sources are removed")

        let opened = try await engine.openArchive(at: url, password: nil)
        defer { Task { await engine.closeSession(opened.address.sessionID) } }
        let names = try await engine.items(at: opened.address).map(\.name).sorted()
        #expect(names == ["Alpha.txt", "Beta.txt", "Docs"], "names are readable without a password")

        if fixture == .encrypted {
            await #expect(throws: (any Error).self) { try await engine.testArchive(at: url, password: nil) }
            await #expect(throws: (any Error).self) { try await engine.testArchive(at: url, password: "wrong") }
            try await engine.testArchive(at: url, password: MobileUITestFixture.password)
        } else {
            try await engine.testArchive(at: url, password: nil)
        }
    }
}
#endif
