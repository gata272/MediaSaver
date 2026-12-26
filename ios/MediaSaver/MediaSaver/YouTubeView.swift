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
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    VStack(alignment: .leading, spacing: Theme.spaceM) {
                        HStack(spacing: 0) {
                            TextField("YouTubeのリンク", text: $urlText,
                                      prompt: Text("https://www.youtube.com/watch?v=…"))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .focused($urlFocused)
                                .onSubmit { Task { await fetch() } }
                            ClearTextButton(text: $urlText)
                        }
                        .appInputField(focused: urlFocused)
                        HStack(spacing: Theme.spaceM) {
                            // 貼り付けたらそのまま取得する（貼る→取得の2手を1手に）
                            Button {
                                pasteAndFetch()
                            } label: {
                                Label("貼り付けて取得", systemImage: "doc.on.clipboard")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isBusy)
                            Button {
                                urlFocused = false
                                Task { await fetch() }
                            } label: {
                                Label(isBusy ? "取得中…" : "動画を取得する",
                                      systemImage: "arrow.down.circle")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .primaryButton()
                            .disabled(isBusy || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }

                    Card {
                        SaveDestinationPicker()
                    }

                    if let progress {
                        Card {
                            DownloadProgressView(progress: progress, label: "ダウンロード中…")
                        }
                        .transition(.opacity)
                    }

                    // 失敗の理由は、操作した場所のすぐ下に出す
                    if !status.isEmpty {
                        StatusBanner(message: status, isError: isError)
                    }

                    if let info {
                        VStack(alignment: .leading, spacing: Theme.spaceS) {
                            SectionLabel(title: "動画", detail: info.clientName)
                            Text(info.title)
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            if !info.fetchLog.isEmpty {
                                Text(info.fetchLog)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        VStack(alignment: .leading, spacing: Theme.spaceS) {
                            SectionLabel(title: "ダウンロード形式")
                            VStack(spacing: 0) {
                                ForEach(Array(options.enumerated()), id: \.element.id) { index, opt in
                                    if index > 0 {
                                        Divider().overlay(Theme.line)
                                            .padding(.leading, 56)
                                    }
                                    Button {
                                        Task { await runDownload(opt) }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: opt.audioOnly
                                                  ? "music.note" : "film")
                                                .foregroundStyle(.secondary)
                                                .frame(width: 44, height: 44)
                                                .background(Theme.placeholder)
                                                .clipShape(RoundedRectangle(
                                                    cornerRadius: Theme.radiusS,
                                                    style: .continuous))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(opt.label)
                                                    .foregroundStyle(.primary)
                                                Text(opt.detail)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "arrow.down.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(isBusy ? Color.secondary : Theme.accent)
                                        }
                                        .frame(minHeight: 56)
                                        .contentShape(Rectangle())
                                    }
                                    .pressable()
                                    .disabled(isBusy)
                                }
                            }
                            .padding(.horizontal, Theme.spaceM)
                            .padding(.vertical, Theme.spaceS)
                            .background(Theme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusM,
                                                          style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.radiusM,
                                                 style: .continuous)
                                    .strokeBorder(Theme.line, lineWidth: 1)
                            )
                        }
                    }

                    if let resultFile {
                        VStack(alignment: .leading, spacing: Theme.spaceS) {
                            SectionLabel(title: "保存")
                            Card {
                                VStack(alignment: .leading, spacing: 4) {
                                    if let resultItem {
                                        resultRow("アプリ内で再生する",
                                                  systemImage: "play.circle") {
                                            if let url = library.resolve(resultItem) {
                                                playing = PlayTarget(url: url)
                                            }
                                        }
                                        HStack(spacing: Theme.spaceS) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Theme.accent)
                                            Text("ライブラリに保存済み")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(minHeight: 44)
                                    } else {
                                        resultRow("アプリ内ライブラリに保存する",
                                                  systemImage: "square.and.arrow.down") {
                                            registerResult()
                                        }
                                    }
                                    Divider().overlay(Theme.line)
                                    resultRow(resultIsAudio
                                              ? "写真アプリに保存する（音声）"
                                              : "写真アプリに保存する",
                                              systemImage: "photo") {
                                        Task { await savePhotos(resultFile, audio: resultIsAudio) }
                                    }
                                    Divider().overlay(Theme.line)
                                    ShareLink(item: resultFile) {
                                        HStack(spacing: 12) {
                                            Image(systemName: "square.and.arrow.up")
                                                .frame(width: 24)
                                            Text("ファイルを共有する")
                                            Spacer()
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .pressable()
                                    if !savedNote.isEmpty {
                                        Text(savedNote)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .padding(.top, 4)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(Theme.spaceM)
                .padding(.top, Theme.spaceS)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(Theme.spring, value: progress != nil)
                .animation(Theme.spring, value: status)
                .animation(Theme.spring, value: info?.title)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.pageBackground)
            .navigationTitle("YouTube動画")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
            .fullScreenCover(item: $playing) { target in
                PlayerView(url: target.url)
            }
        }
    }

    private func resultRow(_ title: String, systemImage: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .frame(width: 24)
                Text(title)
                Spacer()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .pressable()
    }

    /// クリップボードを貼り付け、動画リンクならそのまま取得を始める。
    private func pasteAndFetch() {
        guard let pasted = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty else { return }
        urlText = pasted
        urlFocused = false
        if Innertube.extractVideoID(from: pasted) != nil {
            Task { await fetch() }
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
        if !notes.isEmpty && !isError { Haptics.success() }
    }

    // MARK: - 保存

    private func registerResult() {
        guard let current = resultFile else { return }
        resultItem = library.add(title: info?.title ?? "video", file: current, isAudio: resultIsAudio)
        savedNote = "ライブラリに保存しました"
        Haptics.success()
    }

    private func savePhotos(_ file: URL, audio: Bool) async {
        let (ok, detail) = audio ? await MediaTools.saveAudioToPhotos(file) : await MediaTools.saveToPhotos(file)
        if ok {
            savedNote = "写真アプリに保存しました"
            if isError { status = ""; isError = false }
            Haptics.success()
        } else {
            status = "写真への保存に失敗しました：\(detail)"
            isError = true
            Haptics.error()
        }
    }
}
