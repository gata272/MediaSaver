import SwiftUI
import UIKit

@main
struct MediaSaverApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(favorites)
                .environmentObject(library)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @State private var selectedTab = 0
    @State private var homeInput = ""
    @State private var xUsername = ""
    @State private var youTubeURL = ""
    @StateObject private var galleryModel = GalleryViewModel()

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(input: $homeInput,
                     selectedTab: $selectedTab,
                     xUsername: $xUsername,
                     youTubeURL: $youTubeURL,
                     galleryModel: galleryModel)
                .tabItem { Label("保存", systemImage: "square.and.arrow.down") }
                .tag(0)
            XTabView(model: galleryModel, username: $xUsername, selectedTab: $selectedTab)
                .tabItem { Label("X画像", systemImage: "photo.stack") }
                .tag(1)
            YouTubeView(urlText: $youTubeURL)
                .tabItem { Label("YouTube", systemImage: "play.rectangle") }
                .tag(2)
            LibraryView()
                .tabItem { Label("ライブラリ", systemImage: "play.square.stack") }
                .tag(3)
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
                .tag(4)
        }
    }
}

/// 「保存」タブ。普段使う項目（貼り付け、アカウント指定、保存先）を最上部に置く。
/// 入力を自動判定して、YouTube動画かX画像の画面へ送る。
struct HomeView: View {
    @Binding var input: String
    @Binding var selectedTab: Int
    @Binding var xUsername: String
    @Binding var youTubeURL: String
    @ObservedObject var galleryModel: GalleryViewModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var library: LibraryStore
    @FocusState private var inputFocused: Bool

    private enum Kind {
        case youTube
        case xAccount
        case unknown
    }

    private var kind: Kind {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return .unknown }
        if Innertube.extractVideoID(from: s) != nil,
           s.contains("youtube") || s.contains("youtu.be") {
            return .youTube
        }
        if s.contains("x.com/") || s.contains("twitter.com/") || s.hasPrefix("@") {
            return .xAccount
        }
        // 空白のない短い文字列はXアカウントとして扱う
        if !s.contains(" "), !s.contains("/"), s.count <= 30 {
            return .xAccount
        }
        return .unknown
    }

    private var actionLabel: String {
        switch kind {
        case .youTube: return "動画を取得する"
        case .xAccount: return "画像を見る"
        case .unknown: return "開く"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    VStack(alignment: .leading, spacing: Theme.spaceM) {
                        TextField("YouTubeのリンク、またはXアカウント", text: $input,
                                  prompt: Text("リンクか @アカウント を貼り付け"))
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($inputFocused)
                            .onSubmit { open() }
                        HStack(spacing: Theme.spaceM) {
                            Button {
                                if let s = UIPasteboard.general.string {
                                    input = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            } label: {
                                Label("貼り付ける", systemImage: "doc.on.clipboard")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            Button(actionLabel) {
                                inputFocused = false
                                open()
                            }
                            .primaryButton()
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(kind == .unknown)
                        }
                        if kind == .unknown, !input.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("YouTubeのリンクか、Xのアカウント名を入れてください。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Card {
                        SaveDestinationPicker()
                    }

                    if !settings.recentAccounts.isEmpty || !favorites.favorites.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.spaceS) {
                            SectionLabel(title: "Xアカウント")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: Theme.spaceS) {
                                    ForEach(accountChips, id: \.self) { name in
                                        Button("@\(name)") {
                                            openXAccount(name)
                                        }
                                        .buttonStyle(.bordered)
                                        .buttonBorderShape(.capsule)
                                        .frame(minHeight: 44)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        SectionLabel(title: "ライブラリ",
                                     detail: "\(library.items.count) 件")
                        Button {
                            selectedTab = 3
                        } label: {
                            HStack {
                                Text(library.items.isEmpty
                                     ? "保存したものはここに並びます"
                                     : "保存した動画と画像を見る")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.spaceM)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.pageBackground)
            .navigationTitle("メディア保存")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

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

    private func open() {
        switch kind {
        case .youTube:
            youTubeURL = input.trimmingCharacters(in: .whitespacesAndNewlines)
            selectedTab = 2
        case .xAccount:
            openXAccount(GalleryView.accountName(from: input))
        case .unknown:
            break
        }
    }

    private func openXAccount(_ name: String) {
        guard !name.isEmpty else { return }
        xUsername = name
        guard XClient.isConfigured else {
            selectedTab = 4
            return
        }
        selectedTab = 1
        Task {
            await galleryModel.search(username: name)
            if galleryModel.user != nil {
                settings.rememberAccount(name)
            }
        }
    }
}

/// X画像タブ。画像一覧・フォロー中・お気に入りを上部の切り替えで行き来する。
struct XTabView: View {
    @ObservedObject var model: GalleryViewModel
    @Binding var username: String
    @Binding var selectedTab: Int
    @State private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("表示", selection: $section) {
                Text("画像").tag(0)
                Text("フォロー中").tag(1)
                Text("お気に入り").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.spaceM)
            .padding(.vertical, Theme.spaceS)
            .background(Theme.pageBackground)

            switch section {
            case 1:
                FollowingView()
            case 2:
                FavoritesView()
            default:
                GalleryView(model: model, username: $username, selectedTab: $selectedTab)
            }
        }
    }
}
