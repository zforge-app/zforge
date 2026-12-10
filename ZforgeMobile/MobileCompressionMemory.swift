import Darwin
import Foundation
import os
import UIKit

/// How many threads and how much memory compressing may use on iPhone and iPad.
///
/// iOS ends an app that goes over its memory limit, and 7-Zip's LZMA encoders need many times
/// their dictionary. So iOS offers no thread setting (user decision, 2026-12-10): Compress
/// uses the device's thread limit, then fewer threads, then a smaller dictionary, until 7-Zip's
/// own estimate fits the memory the app can still use. The limits wait for measurements on
/// iPhone and iPad (ZF-96).
enum MobileCompressionMemory {
    /// One tier of the processor's cores (`hw.perflevelN`): its name (“Super”, “Performance”,
    /// “Efficiency”) and its number of cores.
    struct CoreLevel: Equatable {
        var name: String?
        var cores: Int
    }

    /// Threads for compressing: one per core that is not an efficiency core (user decision,
    /// 2026-12-10), so 2 on an A20 Pro, 4 on an M5, and big plus medium cores on chips with three
    /// tiers. When the system does not describe its cores, 2 on iPhone and 4 on iPad.
    @MainActor static var maximumThreads: Int {
        threadLimit(levels: coreLevels, idiom: UIDevice.current.userInterfaceIdiom)
    }

    static func threadLimit(levels: [CoreLevel], idiom: UIUserInterfaceIdiom) -> Int {
        let known = levels.filter { $0.cores > 0 }
        guard !known.isEmpty else { return idiom == .pad ? 4 : 2 }
        guard known.count > 1 else { return known[0].cores }
        let named = known.allSatisfy { $0.name?.isEmpty == false }
        // Without names, the last level (the slowest) is taken for the efficiency cores.
        let fast = named ? known.filter { $0.name != "Efficiency" } : Array(known.dropLast())
        return max(1, fast.reduce(0) { $0 + $1.cores })
    }

    /// The processor's core levels, fastest first.
    static let coreLevels: [CoreLevel] = {
        let count = sysctlInt("hw.nperflevels") ?? 0
        return (0..<max(0, count)).map {
            CoreLevel(name: sysctlString("hw.perflevel\($0).name"),
                      cores: sysctlInt("hw.perflevel\($0).physicalcpu") ?? 0)
        }
    }()

    /// The share of the memory the app can still use that compressing may take. The engine's
    /// buffers and the interface need the rest; ZF-96 is to measure it on devices.
    static let budgetShare = 0.6

    /// The memory compressing may use now.
    static func budget() -> UInt64 {
        let available = UInt64(os_proc_available_memory())
        // The Simulator and Macs have no per-app limit and report 0.
        let limit = available > 0 ? available : ProcessInfo.processInfo.physicalMemory / 2
        return UInt64(Double(limit) * budgetShare)
    }

    /// The options Compress uses: an explicit thread count at the device's limit, then fewer
    /// threads and a smaller dictionary while 7-Zip's estimate is over the budget.
    @MainActor static func fitting(_ options: CompressionOptions) -> CompressionOptions {
        fitting(options, maximumThreads: maximumThreads, budget: budget())
    }

    static func fitting(_ options: CompressionOptions, maximumThreads: Int, budget: UInt64) -> CompressionOptions {
        var result = options.normalized()
        result.threads = result.supportsThreads ? max(1, maximumThreads) : nil
        while estimate(result) > budget, let threads = result.threads, threads > 1 {
            result.threads = threads - 1
        }
        if result.supportsDictionary {
            while estimate(result) > budget,
                  let smaller = CompressionOptions.dictionaryChoices.last(where: { UInt64($0) << 20 < dictionary(of: result) }) {
                result.dictionaryMB = smaller
            }
        }
        return result
    }

    /// Whether a dictionary can be chosen on this device: with one thread, its estimate fits
    /// the budget.
    static func allows(dictionaryMB: Int, in options: CompressionOptions, budget: UInt64) -> Bool {
        var single = options.normalized()
        single.dictionaryMB = dictionaryMB
        single.threads = single.supportsThreads ? 1 : nil
        return estimate(single) <= budget
    }

    // MARK: - 7-Zip's estimate

    /// The dictionary LZMA and LZMA2 use, in bytes: the chosen one, or the level's
    /// (`LzmaEncProps_Normalize` for 64-bit builds).
    static func dictionary(of options: CompressionOptions) -> UInt64 {
        if let megabytes = options.dictionaryMB { return UInt64(megabytes) << 20 }
        let level = options.level
        if level <= 4 { return 1 << (level * 2 + 16) }
        if level <= 8 { return 1 << (level + 20) }
        return 1 << 28
    }

    private enum Method {
        case lzma, lzma2, deflate, bzip2, copy
    }

    private static func method(of options: CompressionOptions) -> Method {
        switch options.format {
        case .tar, .wim: return .copy
        case .xz: return .lzma2
        case .gzip: return .deflate
        case .bzip2: return .bzip2
        case .sevenZip, .zip:
            switch options.method {
            case .automatic: return options.format == .sevenZip ? .lzma2 : .deflate
            case .lzma2: return .lzma2
            case .lzma: return .lzma
            case .deflate, .deflate64: return .deflate
            case .bzip2: return .bzip2
            case .copy: return .copy
            }
        }
    }

    /// The memory 7-Zip estimates for compressing with these options, in bytes: a port of
    /// `CCompressDialog::GetMemoryUsage_Threads_Dict_DecompMem` (7-Zip's GUI). It is an upper
    /// bound: 7-Zip shrinks the dictionary to the size of small inputs.
    static func estimate(_ options: CompressionOptions) -> UInt64 {
        let level = options.supportsLevel ? options.level : 5
        let method = method(of: options)
        let threads = UInt64(max(1, options.threads ?? 1))
        if level == 0 || method == .copy { return 1 << 20 }

        var size: UInt64 = 0
        // 7z adds the executable filter's buffers at level 9.
        if options.format == .sevenZip && level >= 9 {
            size += (12 << 20) * 2 + (5 << 20)
        }
        var mainZipThreads: UInt64 = 1
        if options.format == .zip {
            mainZipThreads = threads
            if mainZipThreads > 1 { size += mainZipThreads * (8 << 23) }
        }

        switch method {
        case .copy:
            return 1 << 20
        case .deflate:
            return size + (4 << 20) * mainZipThreads
        case .bzip2:
            return size + (10 << 20) * threads
        case .lzma, .lzma2:
            let kLzmaMaxDictSize: UInt64 = 15 << 28
            let dict = UInt32(min(dictionary(of: options), kLzmaMaxDictSize))
            var hs = dict - 1
            hs |= hs >> 1
            hs |= hs >> 2
            hs |= hs >> 4
            hs |= hs >> 8
            hs >>= 1
            if hs >= 1 << 24 { hs >>= 1 }
            hs |= (1 << 16) - 1
            if level < 5 { hs |= (256 << 10) - 1 }
            let hashSize = UInt64(hs) + 1

            var perThread = hashSize * 4 + UInt64(dict) * 4
            if level >= 5 { perThread += UInt64(dict) * 4 }
            perThread += 2 << 20

            var encoderThreads: UInt64 = 1
            if threads > 1 && level >= 5 {
                perThread += (2 << 20) + (4 << 20)
                encoderThreads = 2
            }
            let blockThreads = threads / encoderThreads
            let chunkSize: UInt64 = method == .lzma2 && blockThreads != 1 ? lzma2ChunkSize(UInt64(dict)) : 0

            if chunkSize == 0 {
                let maximumBlock = UInt64(UInt32.max - (1 << 16) + 1)
                var block = UInt64(dict) + (1 << 16) + (encoderThreads > 1 ? 1 << 20 : 0)
                block += block >> (block < 1 << 30 ? 1 : 2)
                size += blockThreads * (perThread + min(block, maximumBlock))
            } else {
                size += blockThreads * (perThread + chunkSize)
                let packChunks = blockThreads + blockThreads / 8 + 1
                size += packChunks * chunkSize
            }
            return size
        }
    }

    /// `Get_Lzma2_ChunkSize`: four times the dictionary, between 1 MB and 256 MB, rounded up
    /// to a whole megabyte.
    private static func lzma2ChunkSize(_ dict: UInt64) -> UInt64 {
        let minimum: UInt64 = 1 << 20
        var chunk = min(max(dict << 2, minimum), 1 << 28)
        if chunk < dict { chunk = dict }
        return (chunk + minimum - 1) & ~(minimum - 1)
    }

    // MARK: - sysctl

    private static func sysctlString(_ name: String) -> String? {
        var length = 0
        guard sysctlbyname(name, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: length)
        guard sysctlbyname(name, &bytes, &length, nil, 0) == 0 else { return nil }
        let value = String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return value.isEmpty ? nil : value
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var length = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &length, nil, 0) == 0 else { return nil }
        return Int(value)
    }
}
