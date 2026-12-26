import SwiftUI
import UIKit

/// 自分がフォローしているアカウントの一覧（タップでその人のギャラリーへ）
@MainActor
final class FollowingViewModel: ObservableObject {
    @Published var users: [XUser] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?
    @Published var myUserId: String?

    private var cursor: String?
    private var hasMore = false

    func prepare() async {
        if let saved = KeychainHelper.get("my_user_id"), !saved.isEmpty {
            myUserId = saved
            if users.isEmpty { await reload() }
            return
        }
        myUserId = nil
    }

    func setMyUsername(_ username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            let me = try await XClient.fetchUser(screenName: name)
            KeychainHelper.set(me.restId, for: "my_user_id")
            myUserId = me.restId
            users = []
            await reload()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func resetAccount() {
        KeychainHelper.remove("my_user_id")
        myUserId = nil
        users = []
        cursor = nil
        hasMore = false
    }

    func reload() async {
        guard let myUserId else { return }
        isLoading = true
        errorMessage = nil
        cursor = nil
        hasMore = false
        do {
            let page = try await XClient.fetchFollowing(userId: myUserId, cursor: nil)
            users = page.users
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil && page.nextCursor != ""
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func loadMore() async {
        guard let myUserId, hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        do {
            let page = try await XClient.fetchFollowing(userId: myUserId, cursor: cursor)
            let known = Set(users.map(\.restId))
            users.append(contentsOf: page.users.filter { !known.contains($0.restId) })
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil && page.nextCursor != ""
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoadingMore = false
    }
}

struct FollowingView: View {
    @StateObject private var model = FollowingViewModel()
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var myUsername = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if !XClient.isConfigured {
                    EmptyStateView(
                        systemImage: "key.fill",
                        title: "Cookieが未登録です",
                        message: "まず「設定」タブで登録してください。"
                    )
                } else if model.myUserId == nil {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.spaceM) {
                            SectionLabel(title: "自分のアカウント")
                            HStack(spacing: Theme.spaceS) {
                                HStack(spacing: 0) {
                                    TextField("自分のアカウント", text: $myUsername,
                                              prompt: Text("@アカウント"))
                                        .autocorrectionDisabled()
                                        .textInputAutocapitalization(.never)
                                        .submitLabel(.go)
                                        .focused($inputFocused)
                                        .onSubmit {
                                            Task { await model.setMyUsername(myUsername) }
                                        }
                                    ClearTextButton(text: $myUsername)
                                }
                                .appInputField(focused: inputFocused)
                                // 貼り付けたらそのまま読み込む
                                PasteIconButton(accessibilityLabel: "アカウントを貼り付けて読み込む") {
                                    if let pasted = UIPasteboard.general.string {
                                        myUsername = GalleryView.accountName(from: pasted)
                                        inputFocused = false
                                        Task { await model.setMyUsername(myUsername) }
                                    }
                                }
                            }
                            Button {
                                inputFocused = false
                                Task { await model.setMyUsername(myUsername) }
                            } label: {
                                if model.isLoading {
                                    ProgressView()
                                        .tint(.white)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                } else {
                                    Text("フォロー中を読み込む")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                            }
                            .primaryButton()
                            .disabled(myUsername.trimmingCharacters(in: .whitespaces).isEmpty
                                      || model.isLoading)
                            Text("自分のフォロー一覧を取得するために必要です。設定の自動ログインを使った場合は自動で設定されます。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(Theme.spaceM)
                        .frame(maxWidth: 560, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                } else if model.isLoading && model.users.isEmpty {
                    LoadingStateView()
                } else if model.users.isEmpty {
                    EmptyStateView(
                        systemImage: "person.2",
                        title: "フォロー中が表示されません",
                        message: "右上のメニューから再読み込みできます。"
                    )
                } else {
                    List {
                        ForEach(Array(model.users.enumerated()), id: \.element.restId) { index, user in
                            NavigationLink {
                                UserGalleryScreen(username: user.screenName)
                            } label: {
                                HStack(spacing: Theme.spaceS) {
                                    AccountRow(user: user)
                                    // スワイプせず星印1タップでお気に入り切り替え
                                    Button {
                                        favorites.toggle(user)
                                        Haptics.selection()
                                    } label: {
                                        Image(systemName: favorites.contains(restId: user.restId)
                                              ? "star.fill" : "star")
                                            .contentTransition(.symbolEffect(.replace))
                                            .foregroundStyle(favorites.contains(restId: user.restId)
                                                             ? Theme.accent : Color.secondary)
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel(favorites.contains(restId: user.restId)
                                                        ? "お気に入り解除" : "お気に入り")
                                }
                            }
                            .listRowBackground(Theme.cardBackground)
                            .listRowSeparatorTint(Theme.line)
                            .onAppear {
                                if index >= model.users.count - 8 {
                                    Task { await model.loadMore() }
                                }
                            }
                        }
                        if model.isLoadingMore {
                            HStack(spacing: Theme.spaceS) {
                                Spacer()
                                ProgressView().tint(Theme.accent)
                                Text("さらに読み込み中…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await model.reload()
                    }
                }
            }
            .background(Theme.pageBackground)
            .navigationTitle("フォロー中")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
            .toolbar {
                if model.myUserId != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("フォロー中を再読み込みする") {
                                Task { await model.reload() }
                            }
                            Button("自分のアカウントを設定し直す", role: .destructive) {
                                model.resetAccount()
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let message = model.errorMessage {
                    InlineNoticeBanner(
                        message: message, isError: true,
                        actionTitle: model.myUserId != nil ? "再読み込み" : nil,
                        action: model.myUserId != nil
                            ? { Task { await model.reload() } } : nil
                    ) {
                        model.errorMessage = nil
                    }
                    .padding(.horizontal, Theme.spaceM)
                    .padding(.bottom, Theme.spaceS)
                }
            }
            .animation(Theme.spring, value: model.errorMessage)
            .task {
                await model.prepare()
            }
        }
    }
}
