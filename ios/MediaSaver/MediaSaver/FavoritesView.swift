import SwiftUI
import UIKit

/// お気に入りアカウントの保存（端末内のみ）
@MainActor
final class FavoritesStore: ObservableObject {
    @Published var favorites: [XUser] = []

    private let storageKey = "mediasaver_favorites_v1"

    private struct Record: Codable {
        var restId: String
        var name: String
        var screenName: String
        var avatarURLString: String?
        var mediaCount: Int
    }

    init() {
        load()
    }

    func contains(restId: String) -> Bool {
        favorites.contains { $0.restId == restId }
    }

    func toggle(_ user: XUser) {
        if contains(restId: user.restId) {
            remove(restId: user.restId)
        } else {
            add(user)
        }
    }

    func add(_ user: XUser) {
        guard !contains(restId: user.restId) else { return }
        favorites.insert(user, at: 0)
        save()
    }

    func remove(restId: String) {
        favorites.removeAll { $0.restId == restId }
        save()
    }

    func remove(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        let records = favorites.map {
            Record(
                restId: $0.restId,
                name: $0.name,
                screenName: $0.screenName,
                avatarURLString: $0.avatarURL?.absoluteString,
                mediaCount: $0.mediaCount
            )
        }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return }
        favorites = records.map {
            XUser(
                restId: $0.restId,
                name: $0.name,
                screenName: $0.screenName,
                avatarURL: $0.avatarURLString.flatMap(URL.init(string:)),
                mediaCount: $0.mediaCount
            )
        }
    }
}

/// お気に入りタブ
struct FavoritesView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var username = ""
    @State private var isAdding = false
    @State private var errorMessage: String?
    @State private var query = ""
    @FocusState private var inputFocused: Bool

    private var visibleFavorites: [XUser] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return favorites.favorites }
        return favorites.favorites.filter {
            $0.name.lowercased().contains(q) || $0.screenName.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: Theme.spaceS) {
                    HStack(spacing: 0) {
                        TextField("Xアカウント", text: $username, prompt: Text("@アカウント"))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .focused($inputFocused)
                            .onSubmit { Task { await add() } }
                        ClearTextButton(text: $username)
                    }
                    .appInputField(focused: inputFocused)
                    // 貼り付けたらそのまま追加する（貼る→追加の2手を1手に）
                    PasteIconButton(accessibilityLabel: "アカウントを貼り付けて追加") {
                        if let pasted = UIPasteboard.general.string {
                            username = GalleryView.accountName(from: pasted)
                            inputFocused = false
                            Task { await add() }
                        }
                    }
                    Button {
                        Task { await add() }
                    } label: {
                        if isAdding {
                            ProgressView()
                                .tint(.white)
                                .frame(minWidth: 64, minHeight: 44)
                        } else {
                            Text("追加する")
                                .frame(minHeight: 44)
                        }
                    }
                    .primaryButton()
                    .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
                .padding(Theme.spaceM)

                if let errorMessage {
                    InlineNoticeBanner(message: errorMessage, isError: true) {
                        self.errorMessage = nil
                    }
                    .padding(.horizontal, Theme.spaceM)
                    .padding(.bottom, Theme.spaceS)
                }

                Divider().overlay(Theme.line)

                if favorites.favorites.isEmpty {
                    EmptyStateView(
                        systemImage: "star",
                        title: "お気に入りはまだありません",
                        message: "上の欄から追加するか、画像一覧・フォロー中の星印から登録できます。"
                    )
                } else if visibleFavorites.isEmpty {
                    EmptyStateView(
                        systemImage: "magnifyingglass",
                        title: "見つかりませんでした",
                        message: "「\(query)」に合うアカウントはありません。"
                    )
                } else {
                    List {
                        ForEach(visibleFavorites, id: \.restId) { user in
                            NavigationLink {
                                UserGalleryScreen(username: user.screenName)
                            } label: {
                                AccountRow(user: user)
                            }
                            .listRowBackground(Theme.cardBackground)
                            .listRowSeparatorTint(Theme.line)
                        }
                        .onDelete { offsets in
                            for i in offsets {
                                favorites.remove(restId: visibleFavorites[i].restId)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.pageBackground)
            .navigationTitle("お気に入り")
            .searchable(text: $query, prompt: "名前・IDで探す")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
            .toolbar {
                if !favorites.favorites.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                    }
                }
            }
        }
    }

    private func add() async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isAdding = true
        errorMessage = nil
        do {
            let user = try await XClient.fetchUser(screenName: name)
            if favorites.contains(restId: user.restId) {
                errorMessage = "すでにお気に入りに登録されています"
            } else {
                favorites.add(user)
                username = ""
                Haptics.success()
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isAdding = false
    }
}
