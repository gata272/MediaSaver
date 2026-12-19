import SwiftUI
import UIKit

/// アプリ内ライブラリ（動画・音声・画像）。
struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var playing: PlayTarget? = nil
    @State private var viewingImage: PlayTarget? = nil
    @State private var shareTarget: ShareTarget? = nil
    @State private var alertPath: String? = nil
    @State private var notice: String? = nil
    @State private var query = ""
    @State private var sortOrder: Int = 0  // 0=新しい順 1=古い順 2=サイズ順 3=名前順

    private var visibleItems: [LibraryItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var items = q.isEmpty ? library.items
            : library.items.filter { $0.title.lowercased().contains(q) }
        switch sortOrder {
        case 1: items.sort { $0.savedAt < $1.savedAt }
        case 2: items.sort { $0.sizeBytes > $1.sizeBytes }
        case 3: items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        default: items.sort { $0.savedAt > $1.savedAt }
        }
        return items
    }

    var body: some View {
        NavigationStack {
            Group {
                if library.items.isEmpty {
                    ContentUnavailableView {
                        Label("ライブラリは空です", systemImage: "play.square.stack")
                    } description: {
                        Text("保存先を「ライブラリ」か「両方」にして保存すると、ここに表示されます。")
                    }
                } else {
                    List {
                        Section {
                            LabeledContent("件数", value: query.isEmpty ? "\(library.items.count) 件" : "\(visibleItems.count) / \(library.items.count) 件")
                            LabeledContent("合計サイズ",
                                           value: ByteCountFormatter.string(fromByteCount: library.totalSizeBytes, countStyle: .file))
                        } header: {
                            Text("ライブラリ")
                        }
                        if visibleItems.isEmpty {
                            Text("「\(query)」に合うものはありません。")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visibleItems) { item in
                            Button {
                                open(item)
                            } label: {
                                HStack(spacing: 12) {
                                    ThumbnailView(item: item, store: library)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline)
                                            .lineLimit(2)
                                            .foregroundStyle(.primary)
                                        Text(metaLine(item))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Image(systemName: item.kind == "image" ? "photo" : "play.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                            .pressable()
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    library.remove(item)
                                } label: {
                                    Label("削除する", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    Task { await saveToPhotos(item) }
                                } label: {
                                    Label("写真へ保存", systemImage: "photo")
                                }
                                .tint(Theme.accent)
                                Button {
                                    share(item)
                                } label: {
                                    Label("共有する", systemImage: "square.and.arrow.up")
                                }
                                .tint(.gray)
                            }
                            .contextMenu {
                                Button {
                                    open(item)
                                } label: {
                                    Label(item.kind == "image" ? "画像を見る" : "再生する",
                                          systemImage: item.kind == "image" ? "photo" : "play.circle")
                                }
                                Button {
                                    Task { await saveToPhotos(item) }
                                } label: {
                                    Label("写真アプリに保存する", systemImage: "photo")
                                }
                                Button {
                                    share(item)
                                } label: {
                                    Label("ファイルを共有する", systemImage: "square.and.arrow.up")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    library.remove(item)
                                } label: {
                                    Label("削除する", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("ライブラリ")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "タイトルで探す")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("並び替え", selection: $sortOrder) {
                            Text("新しい順").tag(0)
                            Text("古い順").tag(1)
                            Text("サイズ順").tag(2)
                            Text("名前順").tag(3)
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("並び替え")
                }
            }
            .sheet(item: $shareTarget) { target in
                ShareSheet(url: target.url)
            }
            .fullScreenCover(item: $playing) { target in
                PlayerView(url: target.url)
            }
            .fullScreenCover(item: $viewingImage) { target in
                LibraryImageView(url: target.url)
            }
            .alert("ファイルが見つかりません", isPresented: Binding(
                get: { alertPath != nil },
                set: { if !$0 { alertPath = nil } }
            )) {
                Button("閉じる", role: .cancel) { alertPath = nil }
            } message: {
                Text("保存場所を探しましたが見つかりませんでした。\n\(alertPath ?? "")")
            }
            .alert("保存", isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } }
            )) {
                Button("閉じる", role: .cancel) { notice = nil }
            } message: {
                Text(notice ?? "")
            }
        }
    }

    private func metaLine(_ item: LibraryItem) -> String {
        let kind = item.kind == "image" ? "画像" : (item.isAudio ? "音声" : "動画")
        let size = ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file)
        let date = item.savedAt.formatted(date: .abbreviated, time: .shortened)
        return "\(kind) ・ \(size) ・ \(date)"
    }

    private func open(_ item: LibraryItem) {
        guard let url = library.resolve(item) else {
            alertPath = item.absolutePath
            return
        }
        if item.kind == "image" {
            viewingImage = PlayTarget(url: url)
        } else {
            playing = PlayTarget(url: url)
        }
    }

    private func share(_ item: LibraryItem) {
        if let url = library.resolve(item) {
            shareTarget = ShareTarget(url: url)
        } else {
            alertPath = item.absolutePath
        }
    }

    private func saveToPhotos(_ item: LibraryItem) async {
        guard let url = library.resolve(item) else {
            alertPath = item.absolutePath
            return
        }
        if item.kind == "image" {
            if let data = try? Data(contentsOf: url), await PhotoSaver.save(data: data) {
                notice = "写真アプリに保存しました"
            } else {
                notice = "写真への保存に失敗しました。写真へのアクセス許可を確認してください。"
            }
            return
        }
        let (ok, detail) = item.isAudio ? await MediaTools.saveAudioToPhotos(url)
                                        : await MediaTools.saveToPhotos(url)
        notice = ok ? "写真アプリに保存しました" : "写真への保存に失敗しました：\(detail)"
    }
}

/// ライブラリ内の画像を全画面で見る。
struct LibraryImageView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                    ZoomableImageView(image: image)
                } else {
                    Text("画像を読み込めませんでした")
                        .foregroundStyle(.white)
                }
            }
            .navigationTitle("画像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: url) {
                        Label("共有する", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}
