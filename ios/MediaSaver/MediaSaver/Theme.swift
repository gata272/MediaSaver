import SwiftUI
import UIKit

/// 仮設工房の共通テーマ。
/// 紙色の背景、墨色の文字、強い色は青色1色のみ。余白は 8 / 16 / 24。
enum Theme {
    static let accent = Color(red: 0.130, green: 0.380, blue: 0.780) // 青
    static let accentSoft = accent.opacity(0.12)
    /// 失敗・削除だけに使う意味色の赤（アクセントの青とは分ける）
    static let danger = Color(uiColor: .systemRed)
    static let dangerSoft = danger.opacity(0.10)

    static let spaceS: CGFloat = 8
    static let spaceM: CGFloat = 16
    static let spaceL: CGFloat = 24
    static let spaceXL: CGFloat = 40

    /// 角丸は用途で3段階だけ。メディアのタイルは小さめ、面は中、浮遊バーは大きめ。
    static let radiusS: CGFloat = 10
    static let radiusM: CGFloat = 16
    static let radiusL: CGFloat = 22
    /// ギャラリーグリッドの間隔。メディア同士を近づけ、周囲の余白で呼吸させる。
    static let gridSpacing: CGFloat = 4

    /// 状態変化はこの spring に統一する（跳ねない、素早い）。
    static let spring = Animation.spring(response: 0.35, dampingFraction: 1.0)

    /// 紙色（ライト）/ 墨に近い暗色（ダーク）
    static let pageBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.078, blue: 0.059, alpha: 1)
            : UIColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1)
    })
    static let cardBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.114, blue: 0.090, alpha: 1)
            : UIColor.white
    })
    static let line = Color.primary.opacity(0.10)
    /// 画像読み込み中の下地。紙色より一段だけ沈めた面で、レイアウトを跳ねさせない。
    static let placeholder = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.165, green: 0.149, blue: 0.118, alpha: 1)
            : UIColor(red: 0.937, green: 0.925, blue: 0.890, alpha: 1)
    })
}

/// 影を使わず、細い境界線だけで区切る面。
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            if let detail {
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// ラベルと値を左右に並べる行。
struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceM) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .textSelection(.enabled)
        }
        .font(.subheadline)
    }
}

enum Format {
    static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    static let dateOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日(E)"
        return f
    }()

    static let dayKey: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func percent(_ ratio: Double) -> String {
        String(format: "%.1f%%", ratio * 100)
    }
}

/// 主ボタン。iOS 26では本物のLiquid Glass（glassProminent）、
/// それ以前は従来のborderedProminent。ガラスは浮遊する操作部品にだけ使う。
struct PrimaryButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(Theme.accent)
        } else {
            content.buttonStyle(.borderedProminent).tint(Theme.accent)
        }
    }
}

extension View {
    func primaryButton() -> some View {
        modifier(PrimaryButtonModifier())
    }
}

/// 押した瞬間に少し縮むボタン。タップの手応えを即時に返す（apple_design_feel）。
struct PressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}

extension View {
    func pressable() -> some View { buttonStyle(PressableButtonStyle()) }
}
