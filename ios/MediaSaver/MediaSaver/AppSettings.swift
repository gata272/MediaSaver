import SwiftUI

/// 保存先。普段使う項目なので「保存」タブの最上部と設定の両方から変えられる。
enum SaveDestination: String, CaseIterable, Identifiable {
    case photos
    case library
    case both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .photos: return "写真"
        case .library: return "ライブラリ"
        case .both: return "両方"
        }
    }

    var detail: String {
        switch self {
        case .photos: return "写真アプリに保存します"
        case .library: return "アプリ内ライブラリに保存します"
        case .both: return "写真アプリとアプリ内ライブラリの両方に保存します"
        }
    }

    var includesPhotos: Bool { self == .photos || self == .both }
    var includesLibrary: Bool { self == .library || self == .both }
}

/// アプリ全体で共有する設定と、最近見たXアカウント。
@MainActor
final class AppSettings: ObservableObject {
    @Published var saveDestination: SaveDestination {
        didSet { UserDefaults.standard.set(saveDestination.rawValue, forKey: "save_destination") }
    }
    /// 最近見たXアカウント（新しい順、最大8件）
    @Published private(set) var recentAccounts: [String] = []

    init() {
        let raw = UserDefaults.standard.string(forKey: "save_destination") ?? ""
        saveDestination = SaveDestination(rawValue: raw) ?? .photos
        recentAccounts = UserDefaults.standard.stringArray(forKey: "recent_x_accounts") ?? []
    }

    func rememberAccount(_ screenName: String) {
        let name = screenName.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        recentAccounts.removeAll { $0.lowercased() == name.lowercased() }
        recentAccounts.insert(name, at: 0)
        if recentAccounts.count > 8 { recentAccounts = Array(recentAccounts.prefix(8)) }
        UserDefaults.standard.set(recentAccounts, forKey: "recent_x_accounts")
    }
}

/// 保存先の選択を1行で置く部品（「保存」タブ最上部と設定で共用）。
struct SaveDestinationPicker: View {
    /// Form内ではセグメンテッド表示が不安定な場合があるため、メニュー表示に切り替えられる。
    var useMenuStyle = false
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            HStack(spacing: Theme.spaceM) {
                Text("保存先")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if useMenuStyle {
                    Picker("保存先", selection: $settings.saveDestination) {
                        ForEach(SaveDestination.allCases) { destination in
                            Text(destination.label).tag(destination)
                        }
                    }
                    .pickerStyle(.menu)
                } else {
                    Picker("保存先", selection: $settings.saveDestination) {
                        ForEach(SaveDestination.allCases) { destination in
                            Text(destination.label).tag(destination)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260, minHeight: 36)
                }
            }
            Text(settings.saveDestination.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}

/// X画像を、選んだ保存先へ保存する。
enum ImageSaveService {
    /// 戻り値は失敗した保存先の名前（空なら全て成功）。
    @MainActor
    static func save(data: Data, title: String,
                     destination: SaveDestination,
                     library: LibraryStore) async -> [String] {
        var failed: [String] = []
        if destination.includesPhotos {
            if await !PhotoSaver.save(data: data) { failed.append("写真アプリ") }
        }
        if destination.includesLibrary {
            if library.addImage(title: title, data: data) == nil { failed.append("ライブラリ") }
        }
        return failed
    }
}
