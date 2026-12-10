#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Zforge

/// iPhone and iPad compression limits (user decision, 2026-12-10): no thread setting, one thread
/// per core that is not an efficiency core, and options fitted to 7-Zip's memory estimate.
@MainActor
@Suite("Mobile compression memory")
struct MobileCompressionMemoryTests {
    private static let gib = Double(1 << 30)

    private static func sevenZip(level: Int = 9, dictionaryMB: Int?, threads: Int) -> CompressionOptions {
        var options = CompressionOptions()
        options.format = .sevenZip
        options.level = level
        options.dictionaryMB = dictionaryMB
        options.threads = threads
        return options
    }

    @Test("7-Zip's estimate for LZMA2 at level 9", arguments: [
        (64, 1, 0.687), (64, 2, 0.694), (64, 3, 0.694), (64, 4, 2.419), (64, 6, 3.489),
        (128, 1, 1.343), (256, 1, 2.655), (256, 4, 5.794), (16, 4, 0.669)
    ])
    func lzma2Estimate(dictionaryMB: Int, threads: Int, expectedGiB: Double) {
        let options = Self.sevenZip(dictionaryMB: dictionaryMB, threads: threads)
        let estimate = Double(MobileCompressionMemory.estimate(options)) / Self.gib
        #expect(abs(estimate - expectedGiB) < 0.001)
    }

    @Test("The level's own dictionary (64-bit 7-Zip)")
    func automaticDictionary() {
        func dictionary(_ level: Int) -> UInt64 {
            MobileCompressionMemory.dictionary(of: Self.sevenZip(level: level, dictionaryMB: nil, threads: 1))
        }
        #expect(dictionary(1) == 256 << 10)
        #expect(dictionary(3) == 4 << 20)
        #expect(dictionary(5) == 32 << 20)
        #expect(dictionary(7) == 128 << 20)
        #expect(dictionary(9) == 256 << 20)
    }

    @Test("One thread per core that is not an efficiency core")
    func threadLimits() {
        typealias Level = MobileCompressionMemory.CoreLevel
        // A20 Pro: 2 performance and 4 efficiency cores.
        #expect(MobileCompressionMemory.threadLimit(
            levels: [Level(name: "Performance", cores: 2), Level(name: "Efficiency", cores: 4)], idiom: .phone) == 2)
        // M5: 4 super and 6 efficiency cores (as this Mac reports them).
        #expect(MobileCompressionMemory.threadLimit(
            levels: [Level(name: "Super", cores: 4), Level(name: "Efficiency", cores: 6)], idiom: .pad) == 4)
        // Three tiers: big and medium cores count, small ones do not.
        #expect(MobileCompressionMemory.threadLimit(
            levels: [Level(name: "Super", cores: 2), Level(name: "Performance", cores: 4),
                     Level(name: "Efficiency", cores: 4)], idiom: .pad) == 6)
        // A chip with no efficiency cores uses them all.
        #expect(MobileCompressionMemory.threadLimit(
            levels: [Level(name: "Super", cores: 6), Level(name: "Performance", cores: 12)], idiom: .pad) == 18)
        // Unnamed levels: the slowest is left out.
        #expect(MobileCompressionMemory.threadLimit(
            levels: [Level(name: nil, cores: 2), Level(name: nil, cores: 4)], idiom: .phone) == 2)
        #expect(MobileCompressionMemory.threadLimit(levels: [Level(name: nil, cores: 8)], idiom: .phone) == 8)
        // Not described: iPhone 2, iPad 4.
        #expect(MobileCompressionMemory.threadLimit(levels: [], idiom: .phone) == 2)
        #expect(MobileCompressionMemory.threadLimit(levels: [], idiom: .pad) == 4)
    }

    @Test("Compress uses the device's threads when memory allows")
    func fittingKeepsDeviceThreads() {
        let fitted = MobileCompressionMemory.fitting(
            Self.sevenZip(level: 5, dictionaryMB: 16, threads: 1), maximumThreads: 4, budget: 6 << 30)
        #expect(fitted.threads == 4)
        #expect(fitted.dictionaryMB == 16)
    }

    @Test("Fewer threads first, then a smaller dictionary")
    func fittingReduces() {
        // 64 MB does not fit a 1.5 GiB budget with four threads (2.42 GiB). With three, 7-Zip
        // runs one block on two encoder threads (0.69 GiB), so three is kept.
        let threads = MobileCompressionMemory.fitting(
            Self.sevenZip(dictionaryMB: 64, threads: 4), maximumThreads: 4, budget: 3 << 29)
        #expect(threads.threads == 3)
        #expect(threads.dictionaryMB == 64)
        // Ultra's own 256 MB needs 2.66 GiB even with one thread; 128 MB (1.34 GiB) fits.
        let dictionary = MobileCompressionMemory.fitting(
            Self.sevenZip(dictionaryMB: nil, threads: 2), maximumThreads: 2, budget: 3 << 29)
        #expect(dictionary.threads == 1)
        #expect(dictionary.dictionaryMB == 128)
    }

    @Test("Formats without threads get none")
    func formatsWithoutThreads() {
        var tar = CompressionOptions()
        tar.format = .tar
        #expect(MobileCompressionMemory.fitting(tar, maximumThreads: 4, budget: 1 << 30).threads == nil)
        var zip = CompressionOptions()
        zip.format = .zip
        #expect(MobileCompressionMemory.fitting(zip, maximumThreads: 2, budget: 1 << 30).threads == 2)
    }

    @Test("Dictionaries offered: those that fit with one thread")
    func allowedDictionaries() {
        let options = Self.sevenZip(dictionaryMB: nil, threads: 1)
        #expect(MobileCompressionMemory.allows(dictionaryMB: 128, in: options, budget: 3 << 29))
        #expect(!MobileCompressionMemory.allows(dictionaryMB: 256, in: options, budget: 3 << 29))
    }

    @Test("Profiles keep no thread count")
    func profilesHaveNoThreads() {
        var options = Self.sevenZip(level: 5, dictionaryMB: 1, threads: 3)
        options.threads = 3
        #expect(MobileCompressionProfiles.fitted(options).threads == nil)
        #expect(MobileCompressionProfiles.fitted(options).dictionaryMB == 1)
    }
}
#endif
