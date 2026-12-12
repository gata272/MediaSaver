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

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        ScrollView {
            if let user = model.user {
                HStack(spacing: 12) {
                    CachedImage(url: user.avatarURL)
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name)
                            .font(.headline)
                        Text("@\(user.screenName)  メディア \(user.mediaCount)件")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !model.items.isEmpty {
                        Button {
                            selecting.toggle()
                            if !selecting {
                                checkedIDs = []
                            }
                        } label: {
                            Image(systemName: selecting ? "checkmark.circle.fill" : "checkmark.circle")
                                .font(.title3)
                                .foregroundStyle(selecting ? Theme.accent : .secondary)
                        }
                        .accessibilityLabel("複数選択")
                    }
                    Button {
                        favorites.toggle(user)
                    } label: {
                        Image(systemName: favorites.contains(restId: user.restId) ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(favorites.contains(restId: user.restId) ? Theme.accent : .secondary)
                    }
                    .accessibilityLabel("お気に入り")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            if model.items.isEmpty && !model.isLoading {
                Text("画像が見つかりませんでした。別のアカウントを指定してみてください。")
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        if selecting {
                            if checkedIDs.contains(item.id) {
                                checkedIDs.remove(item.id)
                            } else {
                                checkedIDs.insert(item.id)
                            }
                        } else {
                            selection = GallerySelection(id: item.id)
                        }
                    } label: {
                        CachedImage(url: item.thumbURL)
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fill)
                            .clipped()
                            .overlay(alignment: .topTrailing) {
                                if selecting {
                                    Image(systemName: checkedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(checkedIDs.contains(item.id) ? Theme.accent : .white)
                                        .shadow(radius: 2)
                                        .padding(4)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if index >= model.items.count - 6 {
                            Task { await model.loadMore() }
                        }
                    }
                }
            }
            if model.isLoadingMore {
                ProgressView()
                    .padding()
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                HStack(spacing: 12) {
                    if let progress = saveProgress {
                        ProgressView()
                        Text("保存中… \(progress.done)/\(progress.total)")
                            .font(.subheadline)
                        Spacer()
                        Button("保存を中止する", role: .destructive) {
                            saveTask?.cancel()
                        }
                    } else {
                        Text("\(checkedIDs.count)件選択中")
                            .font(.subheadline)
                        Spacer()
                        Button("すべて保存する") {
                            startBulkSave(model.items)
                        }
                        Button("選択を保存する") {
                            startBulkSave(model.items.filter { checkedIDs.contains($0.id) })
                        }
                        .primaryButton()
                        .disabled(checkedIDs.isEmpty)
                        Button("選択をやめる") {
                            selecting = false
                            checkedIDs = []
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .alert("エラー", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("閉じる", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("保存", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button("閉じる", role: .cancel) { notice = nil }
        } message: {
            Text(notice ?? "")
        }
        .fullScreenCover(item: $selection) { sel in
            MediaPagerView(model: model, initialId: sel.id)
                .environmentObject(settings)
                .environmentObject(library)
                .environmentObject(favorites)
        }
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
                VStack {
                    Spacer()
                    ProgressView("読み込み中…")
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                MediaGridView(model: model)
            }
        }
        .navigationTitle("@\(username)")
        .navigationBarTitleDisplayMode(.inline)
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
                        TextField("Xアカウント", text: $username, prompt: Text("例: nasa"))
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($inputFocused)
                            .onSubmit { performSearch() }
                        Button {
                            if let s = UIPasteboard.general.string {
                                username = Self.accountName(from: s)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("アカウントを貼り付ける")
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
                                    Button("@\(name)") {
                                        username = name
                                        performSearch()
                                    }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .frame(minHeight: 44)
                                }
                            }
                        }
                    }

                    SaveDestinationPicker()
                }
                .padding(Theme.spaceM)

                Divider()

                if !XClient.isConfigured {
                    VStack(spacing: Theme.spaceM) {
                        Spacer()
                        Image(systemName: "key.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("XのCookieが未登録です。設定でログインすると画像を見られます。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("設定を開く") { selectedTab = 4 }
                            .primaryButton()
                            .frame(minHeight: 44)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(Theme.spaceM)
                } else if model.isLoading {
                    VStack {
                        Spacer()
                        ProgressView("読み込み中…")
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if model.user != nil {
                    MediaGridView(model: model)
                } else {
                    VStack(spacing: Theme.spaceS) {
                        Spacer()
                        Image(systemName: "photo.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("アカウントを指定して「画像を見る」を押すと、そのアカウントの投稿画像が一覧表示されます。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(Theme.spaceM)
                }
            }
            .background(Theme.pageBackground)
            .navigationTitle("X画像")
            .navigationBarTitleDisplayMode(.inline)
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
