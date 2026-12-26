import Foundation
import AVFoundation
import SwiftUI
import AVKit

/// アプリ内に保存した動画・音声の記録。
/// LiveContainer ではゲストアプリのデータ配置（コンテナUUID等）が変わり、
/// 保存しておいた絶対パスが指す場所にファイルが無いことがある。
/// そのため再生・保存の直前に「ファイル名」で実ファイルを探し直し、見つかれば記録を自己修復する。
struct LibraryItem: Identifiable, Codable {
    var id: UUID
    var title: String
    var fileName: String = ""
    var absolutePath: String   // 最後に実在を確認できた絶対パス
    var isAudio: Bool
    /// "video" / "audio" / "image"（旧記録は isAudio から推定する）
    var kind: String = "video"
    var savedAt: Date
    var sizeBytes: Int64

    var url: URL {
        URL(fileURLWithPath: absolutePath)
    }

    var effectiveFileName: String {
        if !fileName.isEmpty { return fileName }
        return URL(fileURLWithPath: absolutePath).lastPathComponent
    }
}

final class LibraryStore: ObservableObject {
    @Published var items: [LibraryItem] = []

    private var indexURL: URL {
        DownloadManager.documentsDir.appendingPathComponent("library.json")
    }

    init() { load() }

    func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([LibraryItem].self, from: data) else { return }
        items = decoded
        cleanupOrphans()
    }

    /// ライブラリ全体の合計サイズ
    var totalSizeBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    /// ライブラリに登録されていない、ダウンロード由来のファイル（UUID名のメディア）を掃除する。
    /// 結合の中間ファイルや、登録されないままアプリが終了したダウンロード結果が対象。
    /// 起動時（load）にだけ実行するので、このセッションでダウンロード中のファイルは消えない。
    func cleanupOrphans() {
        let fm = FileManager.default
        let docs = DownloadManager.documentsDir
        guard let files = try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil) else { return }
        let known = Set(items.map { $0.effectiveFileName })
        let mediaExtensions: Set<String> = ["mp4", "m4a", "webm", "mov", "jpg", "jpeg", "png"]
        for url in files {
            guard mediaExtensions.contains(url.pathExtension.lowercased()),
                  !known.contains(url.lastPathComponent),
                  UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil else {
                continue
            }
            try? fm.removeItem(at: url)
        }
    }

    /// ダウンロード済みファイルを「そのままの場所・パス」で登録する（移動しない）
    func add(title: String, file: URL, isAudio: Bool) -> LibraryItem {
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let item = LibraryItem(id: UUID(), title: title, fileName: file.lastPathComponent,
                               absolutePath: file.path, isAudio: isAudio,
                               kind: isAudio ? "audio" : "video",
                               savedAt: Date(), sizeBytes: size)
        items.insert(item, at: 0)
        persist()
        return item
    }

    /// 画像データをアプリ内ライブラリへ登録する（X画像の保存先がライブラリの場合）
    @discardableResult
    func addImage(title: String, data: Data) -> LibraryItem? {
        let file = DownloadManager.documentsDir
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("jpg")
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        let item = LibraryItem(id: UUID(), title: title, fileName: file.lastPathComponent,
                               absolutePath: file.path, isAudio: false, kind: "image",
                               savedAt: Date(), sizeBytes: Int64(data.count))
        items.insert(item, at: 0)
        persist()
        return item
    }

    func remove(_ item: LibraryItem) {
        if let url = resolve(item) {
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.id == item.id }
        persist()
    }

    /// 取り消し可能な削除。ファイルは一時退避し、戻り値で復元できる。
    /// 退避先が返らなかった場合は通常削除として扱う。
    func removeWithUndo(_ item: LibraryItem) -> URL? {
        var trashed: URL? = nil
        if let url = resolve(item) {
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("library-trash-\(item.id.uuidString)-\(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: dest)
            if (try? FileManager.default.moveItem(at: url, to: dest)) != nil {
                trashed = dest
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        items.removeAll { $0.id == item.id }
        persist()
        return trashed
    }

    /// removeWithUndo で消した項目を元に戻す。
    func restore(_ item: LibraryItem, from trashed: URL) {
        let dest = DownloadManager.documentsDir
            .appendingPathComponent(item.effectiveFileName)
        try? FileManager.default.removeItem(at: dest)
        guard (try? FileManager.default.moveItem(at: trashed, to: dest)) != nil else { return }
        var restored = item
        restored.absolutePath = dest.path
        if !items.contains(where: { $0.id == item.id }) {
            items.insert(restored, at: 0)
        }
        persist()
    }

    /// 実ファイルの現在の場所を解決する。見つかれば記録のパスを更新（自己修復）して返す。
    func resolve(_ item: LibraryItem) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: item.absolutePath) {
            return URL(fileURLWithPath: item.absolutePath)
        }
        let name = item.effectiveFileName
        let docs = DownloadManager.documentsDir
        let candidates = [
            docs.appendingPathComponent(name),
            docs.appendingPathComponent("Library").appendingPathComponent(name),
        ]
        for c in candidates where fm.fileExists(atPath: c.path) {
            heal(item, to: c)
            return c
        }
        // コンテナ配置が変わっている場合に備え、ファイル名で再帰検索する
        var roots: [URL] = [docs]
        var root = URL(fileURLWithPath: item.absolutePath)
        for _ in 0..<5 { root = root.deletingLastPathComponent() }
        if root.path != docs.path { roots.append(root) }
        for r in roots {
            if let found = search(r, fileName: name) {
                heal(item, to: found)
                return found
            }
        }
        return nil
    }

    private func search(_ root: URL, fileName: String) -> URL? {
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                                                      options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in en {
            if url.lastPathComponent == fileName { return url }
        }
        return nil
    }

    private func heal(_ item: LibraryItem, to url: URL) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].absolutePath = url.path
        items[idx].fileName = url.lastPathComponent
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

/// ライブラリ行のサムネイル（動画は1秒地点のフレーム、音声はアイコン）。
/// 下地を先に置き、画像はフェードインするので行の高さは跳ねない。
struct ThumbnailView: View {
    let item: LibraryItem
    let store: LibraryStore
    @State private var image: UIImage? = nil

    var body: some View {
        ZStack {
            Theme.placeholder
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Image(systemName: item.kind == "image"
                      ? "photo" : (item.isAudio ? "music.note" : "film"))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 72, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1)
        )
        .overlay(alignment: .bottomLeading) {
            if item.kind != "image" && !item.isAudio && image != nil {
                Image(systemName: "play.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Circle())
                    .padding(4)
            }
        }
        .animation(Theme.spring, value: image != nil)
        .task { await load() }
    }

    private func load() async {
        guard image == nil, let url = store.resolve(item) else { return }
        if item.kind == "image" {
            if let data = try? Data(contentsOf: url) { image = UIImage(data: data) }
            return
        }
        guard !item.isAudio else { return }
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 216, height: 144)
        if let result = try? await gen.image(at: CMTime(seconds: 1, preferredTimescale: 600)) {
            image = UIImage(cgImage: result.image)
        }
    }
}

/// アプリ内プレイヤー（fullScreenCover で使う）。再生失敗時は実際のエラーとパスを表示する。
struct PlayerView: View {
    let url: URL
    @State private var player: AVPlayer
    @State private var errorText = ""
    @Environment(\.dismiss) private var dismiss

    init(url: URL) {
        self.url = url
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: player)
                .ignoresSafeArea()
            if !errorText.isEmpty {
                VStack(spacing: 8) {
                    Text("再生できませんでした")
                        .foregroundStyle(.white)
                        .font(.headline)
                    Text(errorText)
                        .foregroundStyle(.white)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                    Text(url.path)
                        .foregroundStyle(.gray)
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                       let size = (attrs[.size] as? NSNumber)?.int64Value {
                        Text("容量: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))")
                            .foregroundStyle(.gray)
                            .font(.caption2)
                    } else {
                        Text("容量: 取得できませんでした")
                            .foregroundStyle(.gray)
                            .font(.caption2)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .pressable()
            .accessibilityLabel("閉じる")
            .padding()
        }
        .onAppear {
            player.play()
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if let item = player.currentItem, item.status == .failed {
                    let ns = item.error as NSError?
                    errorText = "\(item.error?.localizedDescription ?? "不明なエラー") [\(ns?.domain ?? "-") \(ns?.code ?? 0)]"
                }
            }
        }
        .onDisappear { player.pause() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime, object: player.currentItem)) { note in
            if let e = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError {
                errorText = "\(e.localizedDescription) [\(e.domain) \(e.code)]"
            }
        }
    }
}
