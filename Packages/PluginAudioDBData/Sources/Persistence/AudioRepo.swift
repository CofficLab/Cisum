import MagicKit
import Combine
import Foundation
import LumiUI
import OSLog
import SwiftData
import SwiftUI
import ProviderAudioLibrary

@preconcurrency import Combine

@MainActor
public class AudioRepo: ObservableObject, SuperLog, @unchecked Sendable {
    public nonisolated static let emoji = "🎵"
    public nonisolated static let verbose = false

    private var db: AudioDB
    private var disk: URL

    public convenience init(disk: URL, databaseURL: URL, reason: String) throws {
        let container = try AudioConfigRepo.getContainer(databaseURL: databaseURL)
        try self.init(container: container, disk: disk, reason: reason)
    }

    public init(
        container: ModelContainer,
        disk: URL,
        reason: String,
        eventHandler: @escaping @Sendable (AudioLibraryProvidingEvent) async -> Void = { _ in }
    ) throws {
        if Self.verbose {
            os_log("\(Self.i) with reason: 🐛 \(reason) 💾 with disk: \(disk.shortPath())")
        }

        self.db = AudioDB(container, reason: reason, eventHandler: eventHandler)
        self.disk = disk
    }

    public func getAll(reason: String) async -> [URL] {
        await self.db.allAudioURLs(reason: reason)
    }

    public func get(offset: Int, limit: Int, reason: String) async -> [URL] {
        await self.db.paginateAudioURLs(offset: offset, limit: limit, reason: reason)
    }

    /// 按标题搜索并分页读取 URL（大小写 / 变音符号不敏感）。
    public func searchURLs(matching query: String, offset: Int, limit: Int, reason: String) async -> [URL] {
        await db.searchAudioURLs(matching: query, offset: offset, limit: limit, reason: reason)
    }

    /// 搜索命中的数量。
    public func searchCount(matching query: String) async -> Int {
        await db.countAudios(matching: query)
    }

    public func changeRoot(url: URL) {
        if Self.verbose {
            os_log("\(Self.t)🍋 Change disk to \(url.title)")
        }

        self.updateDisk(url)
    }

    public func updateDisk(_ url: URL) {
        self.disk = url
    }

    public func delete(_ audio: AudioModel, verbose: Bool) async throws {
        try await deleteAudios([audio.url], verbose: verbose)
    }

    public func find(_ url: URL) async -> URL? {
        await db.hasAudio(url) ? url : nil
    }

    public func getFirst() async throws -> URL? {
        try await db.firstAudioURL()
    }

    public func getLast() async throws -> URL? {
        try await db.lastAudioURL()
    }

    /// 紧邻的下一首；曲库末尾返回 `nil`（是否回绕由调用方按播放模式决定）。
    public func getNextOf(_ url: URL?, verbose: Bool = false) async throws -> URL? {
        guard let url, await db.hasAudio(url) else { return nil }
        return try await db.getNextAudioURLOf(url, verbose: verbose)
    }

    /// 紧邻的上一首；曲库开头返回 `nil`（是否回绕由调用方按播放模式决定）。
    public func getPrevOf(_ url: URL?, verbose: Bool = false) async throws -> URL? {
        guard let url, await db.hasAudio(url) else { return nil }
        return try await db.getPrevAudioURLOf(url, verbose: verbose)
    }

    public func getTotalCount() async -> Int {
        await db.getTotalOfAudio()
    }

    public func getStorageRoot() async -> URL {
        self.disk
    }

    public func sort(_ sticky: AudioModel?, reason: String) async {
        await db.sort(sticky?.url, reason: reason)
    }

    public func sort(_ url: URL?, reason: String) async {
        await db.sort(url, reason: reason)
    }

    public func sortRandom(_ sticky: AudioModel?, reason: String, verbose: Bool) async throws {
        try await db.sortRandom(sticky?.url, reason: reason, verbose: verbose)
    }

    public func sortRandom(_ url: URL?, reason: String, verbose: Bool) async throws {
        try await db.sortRandom(url, reason: reason, verbose: verbose)
    }

    /// 删除多个音频文件
    /// - Parameter urls: 要删除的音频文件 URL 数组
    /// - Parameter verbose: 是否输出详细日志
    public func deleteAudios(_ urls: [URL], verbose: Bool = false) async throws {
        if urls.count > 0 {
            try await db.deleteAudiosByURL(disk: disk, urls: urls, verbose: verbose)
        }
    }

    public func sync(_ items: [URL], verbose: Bool = false, isFirst: Bool) async {
        if isFirst {
            await db.initItems(items, verbose: verbose)
        } else {
            await db.syncWithUpdatedItems(items, verbose: verbose)
        }
    }
}
