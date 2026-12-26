import SwiftUI
import UIKit

/// 全画面で共用する小さな部品。
/// 原則: 強い色は青色1色、区切りは細い線、ガラス／素材は浮遊する操作部品だけ。
/// 本文・一覧・ギャラリーは静かな紙色の面に置き、メディア自体を主役にする。

// MARK: - 入力欄

/// 紙色の上に置く入力欄。フォーカス中だけ青色の細い枠で示す。
struct AppInputFieldModifier: ViewModifier {
    var focused: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS + 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusS + 2, style: .continuous)
                    .strokeBorder(focused ? Theme.accent.opacity(0.55) : Theme.line,
                                  lineWidth: focused ? 1.5 : 1)
            )
            .animation(Theme.spring, value: focused)
    }
}

extension View {
    func appInputField(focused: Bool) -> some View {
        modifier(AppInputFieldModifier(focused: focused))
    }

    /// ナビゲーション／タブバーを紙色にそろえる。
    func appChrome() -> some View {
        self
            .toolbarBackground(Theme.pageBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// 44pt の円形アイコンボタン（貼り付け、選択、お気に入りなど）。
struct CircleIconButton: View {
    let systemImage: String
    var isActive = false
    let accessibilityLabel: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isActive ? Theme.accent : Color.secondary)
                .frame(width: 44, height: 44)
                .background(isActive ? Theme.accentSoft : Theme.cardBackground)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
        }
        .pressable()
        .accessibilityLabel(accessibilityLabel)
    }
}

/// 貼り付けボタン。押したら即座に次の動作へ進む画面で使う。
struct PasteIconButton: View {
    var accessibilityLabel = "貼り付ける"
    var action: () -> Void

    var body: some View {
        CircleIconButton(systemImage: "doc.on.clipboard",
                         accessibilityLabel: accessibilityLabel,
                         action: action)
    }
}

/// 入力欄の右端に置くクリアボタン。
struct ClearTextButton: View {
    @Binding var text: String

    var body: some View {
        if !text.isEmpty {
            Button {
                text = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("入力を消す")
        }
    }
}

// MARK: - アカウント

/// 最近見た／お気に入りのアカウントへ1タップで飛ぶチップ。
struct AccountChip: View {
    let name: String
    var isFavorite = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
                Text("@\(name)")
                    .font(.subheadline)
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Theme.cardBackground)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
        }
        .pressable()
    }
}

/// アバター＋名前＋@ID の行（フォロー中・お気に入り共用）。
struct AccountRow: View {
    let user: XUser
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            CachedImage(url: user.avatarURL, placeholderSystemImage: "person.fill")
                .frame(width: 44, height: 44)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(user.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                Text(detail ?? "@\(user.screenName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

// MARK: - 状態表示

/// 空状態。説明は短く、次の一手があればボタン1つだけ置く。
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Theme.spaceM) {
            Spacer()
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .background(Theme.placeholder)
                .clipShape(Circle())
            VStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 320)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .primaryButton()
                    .frame(minHeight: 44)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.spaceL)
    }
}

/// 画面中央の読み込み表示。
struct LoadingStateView: View {
    var message = "読み込み中…"

    var body: some View {
        VStack(spacing: Theme.spaceM) {
            Spacer()
            ProgressView()
                .controlSize(.large)
                .tint(Theme.accent)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// 操作した場所のすぐ下に出す、短い状態・失敗の知らせ。
struct StatusBanner: View {
    let message: String
    var isError = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
            Image(systemName: isError ? "exclamationmark.circle" : "checkmark.circle")
                .foregroundStyle(isError ? Theme.accent : Color.secondary)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isError ? Theme.accentSoft : Theme.placeholder)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// 閉じられるインライン通知。情報・失敗はモーダルにせず、その場に出す。
/// 次の一手（再試行など）がある場合はボタン1つを添える。
struct InlineNoticeBanner: View {
    let message: String
    var isError = false
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onClose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
            Image(systemName: isError ? "exclamationmark.circle" : "checkmark.circle")
                .foregroundStyle(isError ? Theme.accent : Color.secondary)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("通知を閉じる")
        }
        .padding(.leading, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isError ? Theme.accentSoft : Theme.placeholder)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

/// 線形の進捗（ダウンロード・一括保存）。数値は等幅で跳ねさせない。
struct DownloadProgressView: View {
    /// 0...1。nil のときは不定形。
    var progress: Double?
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            HStack {
                Text(label)
                    .font(.subheadline)
                Spacer()
                if let progress {
                    Text("\(Int(progress * 100))%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(Theme.accent)
            } else {
                ProgressView()
                    .tint(Theme.accent)
            }
        }
        .animation(Theme.spring, value: progress)
    }
}

/// グリッド選択時のチェックバッジ。白い下地で写真の上でも読める。
struct SelectionBadge: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Theme.accent : Color.black.opacity(0.28))
            Circle()
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 26, height: 26)
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .scaleEffect(isSelected ? 1 : 0.92)
        .animation(Theme.spring, value: isSelected)
    }
}

/// 設定画面などで使う、状態だけを示す小さなピル。
struct StatusPill: View {
    let title: String
    var isActive = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isActive ? "checkmark.circle.fill" : "circle.dashed")
                .font(.caption)
            Text(title)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(isActive ? Theme.accent : Color.secondary)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(isActive ? Theme.accentSoft : Theme.placeholder)
        .clipShape(Capsule())
    }
}

/// 浮遊する操作バー（選択モードなど）に使う素材。
/// ガラス／素材はここだけ。本文や一覧には使わない。
struct FloatingBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.spaceM)
            .padding(.vertical, 12)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
            .padding(.horizontal, Theme.spaceM)
            .padding(.bottom, Theme.spaceS)
    }
}

extension View {
    func floatingBar() -> some View { modifier(FloatingBarModifier()) }
}

/// 軽い触覚フィードバック（選択・お気に入りなど、状態が変わった瞬間だけ）。
enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
