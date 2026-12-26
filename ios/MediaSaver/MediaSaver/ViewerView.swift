import SwiftUI
import UIKit

/// ピンチ拡大・縮小と、拡大時のスクロール（パン）ができる画像表示
struct ZoomableImageView: UIViewRepresentable {
    var image: UIImage?

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.delegate = context.coordinator
        scrollView.backgroundColor = .black
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        context.coordinator.imageView = imageView
        // ダブルタップで拡大／戻す（ピンチより手数が少ない）
        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        context.coordinator.scrollView = scrollView
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            scrollView.setZoomScale(1.0, animated: false)
            context.coordinator.imageView?.image = image
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > scrollView.minimumZoomScale {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let size = CGSize(width: scrollView.bounds.width / 2.5,
                                  height: scrollView.bounds.height / 2.5)
                let rect = CGRect(x: point.x - size.width / 2,
                                  y: point.y - size.height / 2,
                                  width: size.width, height: size.height)
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}

/// ビューアの1ページ（表示用サイズを読み込んで拡大表示）
/// 表示は large サイズをキャッシュ経由で読み込み、原寸は保存・共有のときだけ取得する。
struct MediaPageView: View {
    var item: MediaItem
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let image {
                ZoomableImageView(image: image)
                    .transition(.opacity)
            } else if failed {
                VStack(spacing: Theme.spaceM) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.7))
                    Text("読み込めませんでした")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
            } else {
                VStack(spacing: Theme.spaceM) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Text("読み込み中…")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .animation(Theme.spring, value: image != nil)
        .task(id: item.id) {
            image = nil
            failed = false
            if let url = item.largeURL, let hit = ImageCache.cachedImage(for: url) {
                image = hit
                return
            }
            do {
                if let url = item.largeURL {
                    image = try await ImageCache.loadImage(url)
                } else if let url = item.origURL {
                    image = try await ImageCache.loadImage(url)
                } else {
                    failed = true
                }
            } catch {
                // large が取得できない場合は原寸で再試行する
                if let url = item.origURL, let loaded = try? await ImageCache.loadImage(url) {
                    image = loaded
                } else {
                    failed = true
                }
            }
        }
    }
}

/// 拡大ビューア：左右スワイプで画像を移動、ピンチで拡大・スクロール
/// ViewModelを直接参照するので、末尾近くでは自動で追加読み込みされ、続きを見ることができる。
struct MediaPagerView: View {
    @ObservedObject var model: GalleryViewModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var currentId: String
    @State private var isSaving = false
    @State private var savedMessage: String?
    @State private var savedIDs: Set<String> = []

    init(model: GalleryViewModel, initialId: String) {
        _model = ObservedObject(wrappedValue: model)
        _currentId = State(initialValue: initialId)
    }

    private var items: [MediaItem] { model.items }

    /// 全ページを一度に作らず、現在位置の前後だけを表示対象にする。
    /// 大きい画像を多数同時に読み込むとメモリ不足で落ちるため。
    private var windowItems: [MediaItem] {
        guard let idx = items.firstIndex(where: { $0.id == currentId }) else {
            return Array(items.prefix(5))
        }
        let lower = max(0, idx - 2)
        let upper = min(items.count, idx + 3)
        return Array(items[lower..<upper])
    }

    private var current: MediaItem? {
        items.first { $0.id == currentId } ?? items.first
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $currentId) {
                    ForEach(windowItems) { item in
                        MediaPageView(item: item)
                            .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .background(Color.black)
                .onChange(of: currentId) { _ in
                    savedMessage = nil
                    if let idx = items.firstIndex(where: { $0.id == currentId }),
                       idx >= items.count - 3 {
                        Task { await model.loadMore() }
                    }
                }

                if let item = current {
                    VStack(spacing: 10) {
                        HStack {
                            if let date = item.createdAt {
                                Text(date, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if items.count > 1, let index = items.firstIndex(of: item) {
                                Text("\(index + 1) / \(items.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 24)
                                    .background(Theme.placeholder)
                                    .clipShape(Capsule())
                            }
                        }
                        HStack(spacing: 12) {
                            Button {
                                Task { await save(item) }
                            } label: {
                                if isSaving {
                                    HStack(spacing: Theme.spaceS) {
                                        ProgressView().tint(.white)
                                        Text("保存中…")
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                } else if savedIDs.contains(item.id) {
                                    Label("保存済み", systemImage: "checkmark.circle.fill")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                } else {
                                    Label("画像を保存する", systemImage: "square.and.arrow.down")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                            }
                            .primaryButton()
                            .disabled(isSaving || savedIDs.contains(item.id))
                            if let url = item.origURL {
                                ShareLink(item: url) {
                                    Image(systemName: "square.and.arrow.up")
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("共有する")
                            }
                            if let url = item.tweetURL {
                                Link(destination: url) {
                                    Image(systemName: "link")
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("ポストを開く")
                            }
                        }
                        if let savedMessage {
                            StatusBanner(message: savedMessage,
                                         isError: savedMessage.contains("失敗"))
                        }
                    }
                    .padding(Theme.spaceM)
                    .background(Theme.pageBackground)
                    .animation(Theme.spring, value: savedMessage)
                    .animation(Theme.spring, value: savedIDs.contains(item.id))
                }
            }
            .navigationTitle("画像")
            .navigationBarTitleDisplayMode(.inline)
            .appChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func save(_ item: MediaItem) async {
        guard let url = item.origURL else { return }
        isSaving = true
        savedMessage = nil
        do {
            let data = try await ImageCache.loadData(url)
            let title = model.user.map { "@\($0.screenName) の画像" } ?? "Xの画像"
            let failed = await ImageSaveService.save(
                data: data, title: title,
                destination: settings.saveDestination, library: library)
            if failed.isEmpty {
                savedIDs.insert(item.id)
                Haptics.success()
            }
            if !failed.isEmpty { Haptics.error() }
            savedMessage = failed.isEmpty
                ? "\(settings.saveDestination.label)に保存しました"
                : "保存に失敗しました（\(failed.joined(separator: "と"))）。写真へのアクセス許可を確認してください。"
        } catch {
            Haptics.error()
            savedMessage = "保存に失敗しました：\(error.localizedDescription)"
        }
        isSaving = false
    }
}
