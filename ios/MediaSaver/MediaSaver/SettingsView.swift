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
                } footer: {
                    Text("「保存」タブと各画面の最上部でも変えられます。")
                }

                XSettingsSection()

                Section {
                    HStack {
                        Text(youTubeSignedIn ? "状態：サインイン済み" : "状態：未サインイン")
                            .font(.subheadline)
                        Spacer()
                        if youTubeSignedIn {
                            Button("サインアウトする", role: .destructive) {
                                Task {
                                    await YouTubeSessionManager.clearYouTubeData()
                                    youTubeSignedIn = false
                                    youTubeStatus = "サインアウトしました"
                                }
                            }
                            .font(.subheadline)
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
                    Text("サインインはGoogleの公式ページ上で行います。パスワードがこのアプリに渡ることはありません。CookieはWebViewのデータストア内だけにあり、送信先は youtube.com のみです。「取得」でアプリが落ちる場合は、Cookieを使う設定をオフのまま使ってください。")
                }

                Section("YouTube動画の注意") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("YouTube側がダウンロードを拒否する動画（403）があります。取得できるかどうかは動画ごとに変わります。")
                        Text("署名付きURLしか返らない動画や、POトークンが必要な動画は取得できません。")
                        Text("取得した動画の権利は各投稿者にあります。私的利用の範囲で使ってください。")
                    }
                    .font(.subheadline)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showYouTubeLogin, onDismiss: {
                Task { youTubeSignedIn = await YouTubeSessionManager.isSignedIn() }
            }) {
                YouTubeLoginView { showYouTubeLogin = false }
            }
        }
    }
}
