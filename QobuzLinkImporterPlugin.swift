import SwiftUI
import UIKit

// MARK: - 自动导入 Qobuz 链接插件
//
// 用法 1：在你现有的 Qobuz 下载器页面里加一个入口
//
//     @State private var showImporter = false
//     @State private var linkText = ""
//
//     Button("自动导入链接") { showImporter = true }
//         .sheet(isPresented: $showImporter) {
//             QobuzLinkImporterView { url in
//                 linkText = url.absoluteString
//                 showImporter = false
//             }
//         }
//
// 用法 2：App 回到前台时自动检测剪贴板里的链接并填入输入框
//
//     .autoImportQobuzLink(isEnabled: true) { url in
//         linkText = url.absoluteString
//     }
//
// 说明：插件只负责提取、去重、排队和填入链接，不自动触发下载。

public enum QobuzLinkKind: String, CaseIterable {
    case album = "专辑"
    case track = "单曲"
    case playlist = "歌单"
    case artist = "歌手"
    case unknown = "链接"
}

public struct QobuzImportedLink: Identifiable, Hashable {
    public var id: String { url.absoluteString }
    public let url: URL
    public let kind: QobuzLinkKind

    public init(url: URL, kind: QobuzLinkKind) {
        self.url = url
        self.kind = kind
    }
}

public enum QobuzLinkImporter {
    private static let hosts: Set<String> = [
        "play.qobuz.com",
        "open.qobuz.com",
        "www.qobuz.com",
        "qobuz.com"
    ]

    /// 从整段文本中提取 Qobuz 链接：支持歌名、歌手、链接混排，去重并保持原顺序。
    public static func extract(from text: String) -> [QobuzImportedLink] {
        let pattern = #"https?://(?:play|open|www)\.qobuz\.com/[^\s<>"'，。；、）)\]}]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        var result: [QobuzImportedLink] = []

        for match in regex.matches(in: text, range: range) {
            guard let matchRange = Range(match.range, in: text) else { continue }
            var raw = String(text[matchRange])
            while let last = raw.last, ".,;!?".contains(last) {
                raw.removeLast()
            }
            guard var components = URLComponents(string: raw),
                  let host = components.host?.lowercased(),
                  hosts.contains(host) else {
                continue
            }

            components.fragment = nil
            components.queryItems = components.queryItems?.filter { item in
                let name = item.name.lowercased()
                return !name.hasPrefix("utm_") && name != "fbclid" && name != "gclid"
            }
            if components.queryItems?.isEmpty == true {
                components.queryItems = nil
            }

            guard let url = components.url else { continue }
            let key = url.absoluteString
            guard seen.insert(key).inserted else { continue }

            let parts = url.pathComponents.map { $0.lowercased() }
            let kind: QobuzLinkKind
            if parts.contains("album") {
                kind = .album
            } else if parts.contains("track") {
                kind = .track
            } else if parts.contains("playlist") {
                kind = .playlist
            } else if parts.contains("artist") {
                kind = .artist
            } else {
                kind = .unknown
            }
            result.append(QobuzImportedLink(url: url, kind: kind))
        }
        return result
    }

    public static func extractFromClipboard() -> [QobuzImportedLink] {
        guard let text = UIPasteboard.general.string else { return [] }
        return extract(from: text)
    }
}

@MainActor
public final class QobuzLinkImportQueue: ObservableObject {
    @Published public private(set) var pending: [QobuzImportedLink] = []
    @Published public private(set) var importedCount = 0

    public init() {}

    @discardableResult
    public func importText(_ text: String) -> Int {
        let links = QobuzLinkImporter.extract(from: text)
        return append(links)
    }

    @discardableResult
    public func importFromClipboard() -> Int {
        append(QobuzLinkImporter.extractFromClipboard())
    }

    public func remove(_ link: QobuzImportedLink) {
        pending.removeAll { $0.id == link.id }
    }

    public func clear() {
        pending.removeAll()
        importedCount = 0
    }

    private func append(_ links: [QobuzImportedLink]) -> Int {
        let existing = Set(pending.map(\.id))
        let newLinks = links.filter { !existing.contains($0.id) }
        pending.append(contentsOf: newLinks)
        importedCount += newLinks.count
        return newLinks.count
    }
}

public struct QobuzLinkImporterView: View {
    @StateObject private var queue = QobuzLinkImportQueue()
    @State private var text = ""
    @State private var message = "粘贴整段文本，或直接读取剪贴板。"
    @Environment(\.dismiss) private var dismiss

    private let onSelect: (URL) -> Void

    public init(onSelect: @escaping (URL) -> Void) {
        self.onSelect = onSelect
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                TextEditor(text: $text)
                    .frame(minHeight: 130)
                    .padding(8)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(.secondary.opacity(0.35))
                    }
                    .onChange(of: text) { _, newValue in
                        let count = queue.importText(newValue)
                        if count > 0 {
                            message = "已自动导入 \(count) 条新链接，共 \(queue.pending.count) 条。"
                        }
                    }

                HStack {
                    Button("读取剪贴板") {
                        if let clipboard = UIPasteboard.general.string {
                            text = clipboard
                        }
                        let count = queue.importFromClipboard()
                        message = count > 0
                            ? "已从剪贴板导入 \(count) 条链接。"
                            : "剪贴板里没有新的 Qobuz 链接。"
                    }
                    .buttonStyle(.borderedProminent)

                    Button("清空") {
                        text = ""
                        queue.clear()
                        message = "已清空。"
                    }
                    .buttonStyle(.bordered)
                }

                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                List(queue.pending) { link in
                    HStack(spacing: 10) {
                        Text(link.kind.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.secondary.opacity(0.15), in: Capsule())
                        Text(link.url.absoluteString)
                            .font(.footnote)
                            .lineLimit(2)
                        Spacer()
                        Button("填入") {
                            onSelect(link.url)
                            dismiss()
                        }
                        .buttonStyle(.bordered)
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) {
                            queue.remove(link)
                        }
                    }
                }
                .listStyle(.plain)
            }
            .padding()
            .navigationTitle("自动导入链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                let count = queue.importFromClipboard()
                if count > 0 {
                    message = "已自动从剪贴板导入 \(count) 条链接。"
                }
            }
        }
    }
}

private struct AutoImportQobuzLinkModifier: ViewModifier {
    let isEnabled: Bool
    let onImport: (URL) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastChangeCount = -1

    func body(content: Content) -> some View {
        content
            .onAppear { checkClipboard() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    checkClipboard()
                }
            }
    }

    private func checkClipboard() {
        guard isEnabled else { return }
        let changeCount = UIPasteboard.general.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount
        if let first = QobuzLinkImporter.extractFromClipboard().first {
            onImport(first.url)
        }
    }
}

public extension View {
    /// 回到前台时自动检测剪贴板，提取到 Qobuz 链接后回调给页面填入输入框。
    func autoImportQobuzLink(isEnabled: Bool = true, onImport: @escaping (URL) -> Void) -> some View {
        modifier(AutoImportQobuzLinkModifier(isEnabled: isEnabled, onImport: onImport))
    }
}
