import SwiftUI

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
                HStack(spacing: 8) {
                    TextField("Xアカウント", text: $username, prompt: Text("例: nasa"))
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { Task { await add() } }
                    Button("お気に入りに追加する") {
                        Task { await add() }
                    }
                    .primaryButton()
                    .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
                .padding(12)

                if favorites.favorites.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "star")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("お気に入りはまだありません。上の欄にアカウントを入れて追加するか、画像一覧やフォロー中の星印から登録できます。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List {
                        ForEach(visibleFavorites, id: \.restId) { user in
                            NavigationLink {
                                UserGalleryScreen(username: user.screenName)
                            } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: user.avatarURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Color.gray.opacity(0.3)
                                    }
                                    .frame(width: 44, height: 44)
                                    .clipShape(Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.name)
                                            .font(.body)
                                            .fontWeight(.medium)
                                            .lineLimit(1)
                                        Text("@\(user.screenName)")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .onDelete { offsets in
                            for i in offsets {
                                favorites.remove(restId: visibleFavorites[i].restId)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("お気に入り")
            .searchable(text: $query, prompt: "名前・IDで探す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !favorites.favorites.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                    }
                }
            }
            .alert("エラー", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("閉じる", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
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
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isAdding = false
    }
}
