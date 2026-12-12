import SwiftUI
import UIKit

struct DownloadOption: Identifiable {
    let id = UUID()
    let label: String
    let detail: String
    let video: YTFormat
    let audio: YTFormat?
    let audioOnly: Bool
}

struct PlayTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// YouTube動画の取得と保存。
/// リンク貼り付けと保存先を最上部に置く。サインインは設定タブへ移した。
struct YouTubeView: View {
    @Binding var urlText: String
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: AppSettings
    @AppStorage("yt_use_cookies") private var useCookies = false

    @State private var info: VideoInfo? = nil
    @State private var options: [DownloadOption] = []
    @State private var status = ""
    @State private var isError = false
    @State private var isBusy = false
    @State private var progress: Double? = nil
    @State private var resultFile: URL? = nil
    @State private var resultIsAudio = false
    @State private var savedNote = ""
    @State private var triedClients: Set<String> = []
    @State private var playing: PlayTarget? = nil
    @State private var resultItem: LibraryItem? = nil
    @FocusState private var urlFocused: Bool

    private let downloader = DownloadManager()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("YouTubeのリンク", text: $urlText,
                              prompt: Text("https://www.youtube.com/watch?v=…"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($urlFocused)
                        .onSubmit { Task { await fetch() } }
                    Button {
                        if let s = UIPasteboard.general.string {
                            urlText = s.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Label("リンクを貼り付ける", systemImage: "doc.on.clipboard")
                    }
                    Button {
                        urlFocused = false
                        Task { await fetch() }
                    } label: {
                        Label(isBusy ? "取得中…" : "動画を取得する", systemImage: "arrow.down.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .primaryButton()
                    .disabled(isBusy || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("YouTubeのリンク")
                }

                Section {
                    SaveDestinationPicker()
                } footer: {
                    Text("ダウンロードが終わると、この保存先へ自動で保存します。")
                }

                if let info {
                    Section("動画") {
                        Text(info.title)
                            .font(.headline)
                        LabeledContent("取得方式", value: info.clientName)
                            .font(.subheadline)
                        if !info.fetchLog.isEmpty {
                            Text(info.fetchLog)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("ダウンロード形式") {
                        ForEach(options) { opt in
                            Button {
                                Task { await runDownload(opt) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(opt.label)
                                            .foregroundStyle(.primary)
                                        Text(opt.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.circle")
                                        .foregroundStyle(Theme.accent)
                                }
                                .frame(minHeight: 44)
                            }
                            .disabled(isBusy)
                        }
                    }
                }

                if let progress {
                    Section("進捗") {
                        ProgressView(value: progress) {
                            Text("ダウンロード中… \(Int(progress * 100))%")
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                    }
                }

                // 失敗の理由は、操作した場所のすぐ下に出す
                if !status.isEmpty {
                    Section {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(isError ? Color.red : Color.primary)
                    }
                }

                if let resultFile {
                    Section("保存") {
                        if let resultItem {
                            Button {
                                if let url = library.resolve(resultItem) {
                                    playing = PlayTarget(url: url)
                                }
                            } label: {
                                Label("アプリ内で再生する", systemImage: "play.circle")
                            }
                            Label("ライブラリに保存済み", systemImage: "checkmark.circle")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Button {
                                registerResult()
                            } label: {
                                Label("アプリ内ライブラリに保存する", systemImage: "square.and.arrow.down")
                            }
                        }
                        Button {
                            Task { await savePhotos(resultFile, audio: resultIsAudio) }
                        } label: {
                            Label(resultIsAudio ? "写真アプリに保存する（音声）" : "写真アプリに保存する",
                                  systemImage: "photo")
                        }
                        ShareLink(item: resultFile) {
                            Label("ファイルを共有する", systemImage: "square.and.arrow.up")
                        }
                        if !savedNote.isEmpty {
                            Text(savedNote)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("YouTube動画")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $playing) { target in
                PlayerView(url: target.url)
            }
        }
    }

    // MARK: - 取得

    private func fetch() async {
        triedClients = []
        await doFetch()
    }

    private func doFetch() async {
        guard let vid = Innertube.extractVideoID(from: urlText) else {
            status = "YouTubeのリンクから動画IDを読み取れませんでした。リンク全体を貼り付けて、もう一度取得してください。"
            isError = true
            return
        }
        isBusy = true
        status = "取得中…"
        isError = false
        resultFile = nil
        resultItem = nil
        savedNote = ""
        defer { isBusy = false }
        do {
            let v = try await Innertube.fetchInfo(videoID: vid, excluding: triedClients, useCookies: useCookies)
            triedClients.insert(v.clientName)
            info = v
            options = buildOptions(v)
            status = options.isEmpty ? "使える形式が見つかりませんでした。この動画は直接リンクが返らない形式の可能性があります。" : ""
            isError = options.isEmpty
        } catch {
            info = nil
            options = []
            status = Self.failureReason(error.localizedDescription)
            isError = true
        }
    }

    /// 403など、YouTube側の拒否は直せない前提で理由をその場に書く。
    static func failureReason(_ message: String) -> String {
        if message.contains("403") {
            return """
            YouTube側がダウンロードを拒否しました（403）。
            取得できるかどうかは動画ごとに変わり、方式を変えても通らない動画があります。\
            時間をおいて再試行するか、設定でサインインのCookieを使う設定にしてから取得し直してください。

            詳細: \(message)
            """
        }
        if message.lowercased().contains("bot") || message.contains("Sign in") {
            return """
            YouTube側にbot確認で止められました。
            設定タブでYouTubeにサインインし、「サインインのCookieを取得に使う」をオンにしてから取得し直してください。

            詳細: \(message)
            """
        }
        return message
    }

    private func buildOptions(_ v: VideoInfo) -> [DownloadOption] {
        var out: [DownloadOption] = []
        for f in v.muxed where f.mimeType.contains("mp4") {
            out.append(DownloadOption(label: "\(f.qualityLabel) 動画", detail: "単一ファイル / mp4",
                                      video: f, audio: nil, audioOnly: false))
        }
        if let bestV = v.videos.first(where: { $0.mimeType.contains("mp4") && $0.codecIsMP4Friendly }),
           let bestA = v.audios.first(where: { $0.audioIsMP4Friendly }) {
            out.append(DownloadOption(label: "\(bestV.qualityLabel) 動画（高画質）", detail: "映像と音声を結合 / mp4",
                                      video: bestV, audio: bestA, audioOnly: false))
        }
        if let a = v.audios.first(where: { $0.audioIsMP4Friendly }) ?? v.audios.first {
            let ext = a.mimeType.contains("mp4") ? "m4a" : "webm"
            out.append(DownloadOption(label: "音声のみ", detail: "\(ext) / \(a.bitrate / 1000)kbps",
                                      video: a, audio: nil, audioOnly: true))
        }
        return out
    }

    // MARK: - ダウンロード

    /// ライブラリ未登録のまま残っている前回のダウンロード結果を掃除する
    private func discardUnregisteredResult() {
        guard let old = resultFile else { return }
        let registered = library.items.contains { $0.effectiveFileName == old.lastPathComponent }
        if !registered {
            try? FileManager.default.removeItem(at: old)
        }
        resultFile = nil
    }

    private func runDownload(_ opt: DownloadOption) async {
        guard let v = info else { return }
        discardUnregisteredResult()
        isBusy = true
        progress = 0
        status = "ダウンロード中…"
        isError = false
        savedNote = ""
        defer { isBusy = false; progress = nil }
        do {
            let first = try await downloader.download(urlString: opt.video.url, userAgent: v.userAgent, clientNameHeader: v.clientNameHeader, clientVersion: v.clientVersion, visitorData: v.visitorData, fileExtension: opt.video.suggestedFileExtension) { p in
                Task { @MainActor in progress = p }
            }
            var final = first
            if let audioFmt = opt.audio {
                status = "音声をダウンロード中…"
                let audioFile = try await downloader.download(urlString: audioFmt.url, userAgent: v.userAgent, clientNameHeader: v.clientNameHeader, clientVersion: v.clientVersion, visitorData: v.visitorData, fileExtension: audioFmt.suggestedFileExtension) { p in
                    Task { @MainActor in progress = p }
                }
                status = "結合中…"
                final = try await MediaTools.mux(video: first, audio: audioFile)
                // 結合できたら中間ファイル（映像・音声）は削除する
                try? FileManager.default.removeItem(at: first)
                try? FileManager.default.removeItem(at: audioFile)
            }
            resultIsAudio = opt.audioOnly
            resultFile = final
            if opt.audioOnly, !opt.video.mimeType.contains("mp4") {
                status = "ダウンロード完了（webm音声のため、共有から保存してください）"
            } else {
                status = "ダウンロード完了"
            }
            await autoSave(final, audio: opt.audioOnly)
        } catch {
            let msg = error.localizedDescription
            if msg.contains("403"), triedClients.count < Innertube.totalClients {
                status = "方式 \(v.clientName) では403でした。別の方式で取り直します…"
                isError = false
                isBusy = false
                progress = nil
                await doFetch()
                if let nv = info {
                    status = "方式 \(nv.clientName) で取り直しました。形式をもう一度選んでください"
                }
            } else {
                status = Self.failureReason(msg)
                isError = true
            }
        }
    }

    /// 選んだ保存先へ自動で保存する。失敗したら理由をその場に出す。
    private func autoSave(_ file: URL, audio: Bool) async {
        var notes: [String] = []
        if settings.saveDestination.includesLibrary {
            resultItem = library.add(title: info?.title ?? "video", file: file, isAudio: audio)
            notes.append("ライブラリに保存しました")
        }
        if settings.saveDestination.includesPhotos {
            let (ok, detail) = audio ? await MediaTools.saveAudioToPhotos(file)
                                     : await MediaTools.saveToPhotos(file)
            if ok {
                notes.append("写真アプリに保存しました")
            } else {
                status = "写真への保存に失敗しました：\(detail)"
                isError = true
            }
        }
        savedNote = notes.joined(separator: "\n")
    }

    // MARK: - 保存

    private func registerResult() {
        guard let current = resultFile else { return }
        resultItem = library.add(title: info?.title ?? "video", file: current, isAudio: resultIsAudio)
        savedNote = "ライブラリに保存しました"
    }

    private func savePhotos(_ file: URL, audio: Bool) async {
        let (ok, detail) = audio ? await MediaTools.saveAudioToPhotos(file) : await MediaTools.saveToPhotos(file)
        if ok {
            savedNote = "写真アプリに保存しました"
            if isError { status = ""; isError = false }
        } else {
            status = "写真への保存に失敗しました：\(detail)"
            isError = true
        }
    }
}
