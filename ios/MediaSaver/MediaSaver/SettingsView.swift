import SwiftUI

/// 設定。保存先を先頭に置き、XとYouTubeのログインをまとめる。
struct SettingsView: View {
    @AppStorage("yt_use_cookies") private var useCookies = false
    @State private var showYouTubeLogin = false
    @State private var youTubeSignedIn = false
    @State private var youTubeStatus = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SaveDestinationPicker(useMenuStyle: true)
                } header: {
                    Text("保存先")
                }

                XSettingsSection()

                Section {
                    HStack {
                        Text("状態")
                        Spacer()
                        StatusPill(title: youTubeSignedIn ? "サインイン済み" : "未サインイン",
                                   isActive: youTubeSignedIn)
                    }
                    if youTubeSignedIn {
                        Button("サインアウトする", role: .destructive) {
                            Task {
                                await YouTubeSessionManager.clearYouTubeData()
                                youTubeSignedIn = false
                                youTubeStatus = "サインアウトしました"
                            }
                        }
                    }
                    Button {
                        showYouTubeLogin = true
                    } label: {
                        Label("YouTubeにサインインする", systemImage: "person.crop.circle")
                    }
                    Button("サインイン状態を確認する") {
                        Task { youTubeSignedIn = await YouTubeSessionManager.isSignedIn() }
                    }
                    Toggle("サインインのCookieを取得に使う", isOn: $useCookies)
                    if !youTubeStatus.isEmpty {
                        Text(youTubeStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("YouTubeアカウント")
                } footer: {
                    Text("サインインはGoogleの公式ページ上で行います。CookieはWebView内だけにあり、送信先は youtube.com のみです。")
                }

                Section("注意") {
                    Text("YouTube側が拒否する動画（403）や、署名付きURL・POトークンが必要な動画は取得できません。取得した動画の権利は各投稿者にあります。私的利用の範囲で使ってください。")
                        .font(.subheadline)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.pageBackground)
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
            .task {
                youTubeSignedIn = await YouTubeSessionManager.isSignedIn()
            }
            .sheet(isPresented: $showYouTubeLogin, onDismiss: {
                Task { youTubeSignedIn = await YouTubeSessionManager.isSignedIn() }
            }) {
                YouTubeLoginView { showYouTubeLogin = false }
            }
        }
    }
}
