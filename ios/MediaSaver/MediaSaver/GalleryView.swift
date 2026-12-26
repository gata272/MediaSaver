import SwiftUI
import Photos
import UIKit

/// 写真ライブラリへの保存
enum PhotoSaver {
    static func save(data: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

@MainActor
final class GalleryViewModel: ObservableObject {
    @Published var user: XUser?
    @Published var items: [MediaItem] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?

    private var cursor: String?
    private var hasMore = false

    func search(username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        user = nil
        items = []
        cursor = nil
        hasMore = false
        do {
            let fetchedUser = try await XClient.fetchUser(screenName: name)
            user = fetchedUser
            let page = try await XClient.fetchMedia(userId: fetchedUser.restId, cursor: nil)
            items = page.items
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            // 画像が0件でもカーソルがあれば先へ進む（最大3ページ連続で）
            var extra = 0
            while items.isEmpty && hasMore && extra < 3 {
                extra += 1
                try await loadMoreInternal()
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore, user != nil else { return }
        isLoadingMore = true
        do {
            try await loadMoreInternal()
            var extra = 0
            while hasMore && extra < 3 {
                // 直近ページで新規画像が増えなかった場合は続けて読み込む
                let before = items.count
                try await loadMoreInternal()
                if items.count > before { break }
                extra += 1
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoadingMore = false
    }

    private func loadMoreInternal() async throws {
        guard let user else { return }
        let page = try await XClient.fetchMedia(userId: user.restId, cursor: cursor)
        let known = Set(items.map(\.id))
        items.append(contentsOf: page.items.filter { !known.contains($0.id) })
        cursor = page.nextCursor
        hasMore = page.nextCursor != nil && page.nextCursor != ""
    }
}

/// ビューア表示用（タップした画像のID）
struct GallerySelection: Identifiable {
    var id: String
}

/// ユーザーヘッダー＋画像グリッド（ギャラリータブとフォロー中タブで共用）
struct MediaGridView: View {
    @ObservedObject var model: GalleryViewModel
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @State private var selection: GallerySelection?
    @State private var selecting = false
    @State private var checkedIDs: Set<String> = []
    @State private var saveProgress: (done: Int, total: Int)? = nil
    @State private var saveTask: Task<Void, Never>? = nil
    @State private var notice: String? = nil
    @State private var noticeIsError = false

    private let columns = [
        GridItem(.flexible(), spacing: Theme.gridSpacing),
        GridItem(.flexible(), spacing: Theme.gridSpacing),
        GridItem(.flexible(), spacing: Theme.gridSpacing),
    ]

    private var allChecked: Bool {
        !model.items.isEmpty && checkedIDs.count == model.items.count
    }

    var body: some View {
        ScrollView {
            if let user = model.user {
                HStack(spacing: 12) {
                    CachedImage(url: user.avatarURL, placeholderSystemImage: "person.fill")
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text("@\(user.screenName) ・ メディア \(user.mediaCount)件")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if !model.items.isEmpty {
                        CircleIconButton(
                            systemImage: selecting ? "checkmark.circle.fill" : "checkmark.circle",
                            isActive: selecting,
                            accessibilityLabel: "複数選択"
                        ) {
                            withAnimation(Theme.spring) {
                                selecting.toggle()
                                if !selecting { checkedIDs = [] }
                            }
                            Haptics.selection()
                        }
                    }
                    CircleIconButton(
                        systemImage: favorites.contains(restId: user.restId) ? "star.fill" : "star",
                        isActive: favorites.contains(restId: user.restId),
                        accessibilityLabel: "お気に入り"
                    ) {
                        favorites.toggle(user)
                        Haptics.selection()
                    }
                }
                .padding(.horizontal, Theme.spaceM)
                .padding(.top, Theme.spaceS)
                .padding(.bottom, Theme.spaceM)
            }

            if model.items.isEmpty && !model.isLoading {
                EmptyStateView(
                    systemImage: "photo.on.rectangle.angled",
                    title: "画像が見つかりませんでした",
                    message: "別のアカウントを指定してみてください。"
                )
                .frame(minHeight: 320)
            }
            LazyVGrid(columns: columns, spacing: Theme.gridSpacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        if selecting {
                            toggleChecked(item)
                        } else {
                            selection = GallerySelection(id: item.id)
                        }
                    } label: {
                        CachedImage(url: item.thumbURL)
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS,
                                                          style: .continuous))
                            .overlay {
                                if selecting {
                                    if !checkedIDs.contains(item.id) {
                                        RoundedRectangle(cornerRadius: Theme.radiusS,
                                                         style: .continuous)
                                            .fill(Color.black.opacity(0.18))
                                    }
                                    RoundedRectangle(cornerRadius: Theme.radiusS,
                                                     style: .continuous)
                                        .strokeBorder(
                                            checkedIDs.contains(item.id)
                                                ? Theme.accent : Color.clear,
                                            lineWidth: 3)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if selecting {
                                    SelectionBadge(isSelected: checkedIDs.contains(item.id))
                                        .padding(6)
                                }
                            }
                            .scaleEffect(selecting && checkedIDs.contains(item.id) ? 0.97 : 1)
                            .animation(Theme.spring, value: checkedIDs.contains(item.id))
                            .animation(Theme.spring, value: selecting)
                    }
                    .pressable()
                    .contextMenu {
                        // 長押しから直接保存・選択へ（ビューアを開く手数を省く）
                        Button {
                            startBulkSave([item])
                        } label: {
                            Label("この画像を保存する", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            withAnimation(Theme.spring) {
                                selecting = true
                                checkedIDs.insert(item.id)
                            }
                            Haptics.selection()
                        } label: {
                            Label("選択する", systemImage: "checkmark.circle")
                        }
                        if let url = item.origURL {
                            ShareLink(item: url) {
                                Label("共有する", systemImage: "square.and.arrow.up")
                            }
                        }
                        if let url = item.tweetURL {
                            Link(destination: url) {
                                Label("ポストを開く", systemImage: "link")
                            }
                        }
                    }
                    .onAppear {
                        if index >= model.items.count - 6 {
                            Task { await model.loadMore() }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.spaceM)
            if model.isLoadingMore {
                HStack(spacing: Theme.spaceS) {
                    ProgressView()
                        .tint(Theme.accent)
                    Text("さらに読み込み中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.spaceM)
            } else if !model.items.isEmpty {
                Color.clear.frame(height: Theme.spaceM)
            }
        }
        .background(Theme.pageBackground)
        .safeAreaInset(edge: .bottom) {
            if selecting || saveProgress != nil {
                selectionBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: selecting)
        .animation(Theme.spring, value: saveProgress != nil)
        .overlay(alignment: .top) {
            if let message = model.errorMessage {
                InlineNoticeBanner(
                    message: message, isError: true,
                    actionTitle: model.items.isEmpty ? nil : "再読み込み",
                    action: model.items.isEmpty
                        ? nil : { Task { await model.loadMore() } }
                ) {
                    model.errorMessage = nil
                }
                .padding(.horizontal, Theme.spaceM)
                .padding(.top, Theme.spaceS)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice, saveProgress == nil {
                InlineNoticeBanner(message: notice, isError: noticeIsError) {
                    self.notice = nil
                }
                .padding(.horizontal, Theme.spaceM)
                .padding(.bottom, Theme.spaceS)
            }
        }
        .animation(Theme.spring, value: model.errorMessage)
        .animation(Theme.spring, value: notice)
        .fullScreenCover(item: $selection) { sel in
            MediaPagerView(model: model, initialId: sel.id)
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(favorites)
        }
    }

    /// 選択モードの浮遊バー。進捗・全選択・保存をここに集約する。
    private var selectionBar: some View {
        VStack(spacing: 12) {
            if let progress = saveProgress {
                HStack(spacing: 12) {
                    DownloadProgressView(
                        progress: progress.total > 0
                            ? Double(progress.done) / Double(progress.total) : nil,
                        label: "保存中… \(progress.done)/\(progress.total)件")
                    Button(role: .destructive) {
                        saveTask?.cancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("保存を中止する")
                }
            } else {
                HStack(spacing: Theme.spaceS) {
                    Text("\(checkedIDs.count)件選択中")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    Spacer()
                    Button(allChecked ? "選択を解除" : "すべて選択") {
                        withAnimation(Theme.spring) {
                            checkedIDs = allChecked ? [] : Set(model.items.map(\.id))
                        }
                        Haptics.selection()
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    Button {
                        withAnimation(Theme.spring) {
                            selecting = false
                            checkedIDs = []
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("選択をやめる")
                }
                HStack(spacing: Theme.spaceM) {
                    Button("すべて保存") {
                        startBulkSave(model.items)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    Button("選択を保存する") {
                        startBulkSave(model.items.filter { checkedIDs.contains($0.id) })
                    }
                    .primaryButton()
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(checkedIDs.isEmpty)
                }
            }
        }
        .floatingBar()
    }

    private func toggleChecked(_ item: MediaItem) {
        withAnimation(Theme.spring) {
            if checkedIDs.contains(item.id) {
                checkedIDs.remove(item.id)
            } else {
                checkedIDs.insert(item.id)
            }
        }
        Haptics.selection()
    }

    /// まとめて保存（原寸をキャッシュ経由で取得し、1枚ずつ写真ライブラリへ）
    private func startBulkSave(_ targets: [MediaItem]) {
        guard !targets.isEmpty, saveTask == nil else { return }
        saveProgress = (done: 0, total: targets.count)
        saveTask = Task {
            var done = 0
            var failed = 0
            for item in targets {
                if Task.isCancelled { break }
                guard let url = item.origURL else {
                    failed += 1
                    done += 1
                    saveProgress = (done: done, total: targets.count)
                    continue
                }
                do {
                    let data = try await ImageCache.loadData(url)
                    let title = model.user.map { "@\($0.screenName) の画像" } ?? "Xの画像"
                    let failedDestinations = await ImageSaveService.save(
                        data: data, title: title,
                        destination: settings.saveDestination, library: library)
                    if !failedDestinations.isEmpty { failed += 1 }
                } catch {
                    failed += 1
                }
                done += 1
                saveProgress = (done: done, total: targets.count)
            }
            let wasCancelled = Task.isCancelled
            saveTask = nil
            saveProgress = nil
            selecting = false
            checkedIDs = []
            if !wasCancelled && failed == 0 {
                Haptics.success()
            } else if failed > 0 {
                Haptics.error()
            }
            noticeIsError = failed > 0
            if wasCancelled {
                notice = "\(done)/\(targets.count)件まで保存して中止しました"
            } else if failed == 0 {
                notice = "\(done)件すべて保存しました"
            } else {
                notice = "\(done - failed)件を保存しました（\(failed)件失敗）。写真へのアクセス許可と通信を確認してください。"
            }
        }
    }
}

/// フォロー中タブから開く、特定ユーザーのギャラリー画面
struct UserGalleryScreen: View {
    var username: String
    @StateObject private var model = GalleryViewModel()
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Group {
            if model.user == nil && model.errorMessage == nil {
                LoadingStateView()
            } else {
                MediaGridView(model: model)
            }
        }
        .background(Theme.pageBackground)
        .navigationTitle("@\(username)")
        .navigationBarTitleDisplayMode(.inline)
        .appChrome()
        .task {
            await model.search(username: username)
            if model.user != nil {
                settings.rememberAccount(username)
            }
        }
    }
}

/// X画像タブの本体。アカウント指定と保存先を最上部に常時置く。
struct GalleryView: View {
    @ObservedObject var model: GalleryViewModel
    @Binding var username: String
    @Binding var selectedTab: Int
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var favorites: FavoritesStore
    @FocusState private var inputFocused: Bool

    /// 最近見たアカウントとお気に入りを合わせた候補（重複なし）
    private var accountChips: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for name in settings.recentAccounts + favorites.favorites.map(\.screenName) {
            let key = name.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                out.append(name)
            }
        }
        return Array(out.prefix(12))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: Theme.spaceM) {
                    HStack(spacing: Theme.spaceS) {
                        HStack(spacing: 0) {
                            TextField("Xアカウント", text: $username, prompt: Text("@アカウント"))
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .submitLabel(.search)
                                .focused($inputFocused)
                                .onSubmit { performSearch() }
                            ClearTextButton(text: $username)
                        }
                        .appInputField(focused: inputFocused)
                        // 貼り付けたらそのまま検索する（貼る→見るの2手を1手に）
                        PasteIconButton(accessibilityLabel: "アカウントを貼り付けて見る") {
                            if let pasted = UIPasteboard.general.string {
                                username = Self.accountName(from: pasted)
                                inputFocused = false
                                performSearch()
                            }
                        }
                        Button("画像を見る") {
                            inputFocused = false
                            performSearch()
                        }
                        .primaryButton()
                        .frame(minHeight: 44)
                        .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || model.isLoading)
                    }

                    if !accountChips.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.spaceS) {
                                ForEach(accountChips, id: \.self) { name in
                                    AccountChip(
                                        name: name,
                                        isFavorite: favorites.favorites.contains {
                                            $0.screenName.lowercased() == name.lowercased()
                                        }
                                    ) {
                                        username = name
                                        performSearch()
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .scrollClipDisabled()
                    }

                    SaveDestinationPicker()
                }
                .padding(Theme.spaceM)

                Divider()
                    .overlay(Theme.line)

                if !XClient.isConfigured {
                    EmptyStateView(
                        systemImage: "key.fill",
                        title: "XのCookieが未登録です",
                        message: "設定でログインすると画像を見られます。",
                        actionTitle: "設定を開く"
                    ) {
                        selectedTab = 4
                    }
                } else if model.isLoading {
                    LoadingStateView()
                } else if model.user != nil {
                    MediaGridView(model: model)
                } else {
                    EmptyStateView(
                        systemImage: "photo.stack",
                        title: "アカウントを指定してください",
                        message: "投稿画像がここに一覧表示されます。"
                    )
                }
            }
            .background(Theme.pageBackground)
            .navigationTitle("X画像")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
        }
    }

    private func performSearch() {
        let name = Self.accountName(from: username)
        username = name
        guard !name.isEmpty else { return }
        guard XClient.isConfigured else {
            selectedTab = 4
            return
        }
        Task {
            await model.search(username: name)
            if model.user != nil {
                settings.rememberAccount(name)
            }
        }
    }

    /// 貼り付けた文字列（@付き、プロフィールURL、ポストURL）からアカウント名を取り出す。
    static func accountName(from input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = s.range(of: "x.com/") ?? s.range(of: "twitter.com/") {
            s = String(s[range.upperBound...])
            s = s.split(separator: "/").first.map(String.init) ?? s
            s = s.split(separator: "?").first.map(String.init) ?? s
        }
        return s.replacingOccurrences(of: "@", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}
