import AVFoundation
import StoreKit
import SwiftUI
import UIKit

struct PaywallSheet: View {
    let source: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var didConvert = false
    @State private var toast = ""
    private let purchases = Purchases.shared

    private var busy: Bool { purchases.isPurchasing || purchases.isRestoring }

    var body: some View {
        GeometryReader { geometry in
            let artWidth = min(geometry.size.width * 0.42, max(0, geometry.size.width - 330))
            HStack(spacing: 0) {
                RiderPreview(playing: !reduceMotion && scenePhase == .active)
                    .frame(width: artWidth, height: geometry.size.height)
                    .accessibilityHidden(true)
                    .background(Color(red: 1, green: 253 / 255, blue: 246 / 255).ignoresSafeArea())
                    .overlay(alignment: .topLeading) {
                        BackCircleButton { dismiss() }.padding(10)
                    }
                    #if DEBUG
                    .overlay(alignment: .bottomLeading) {
                        Button("Remove purchase") {
                            didConvert = true
                            purchases.debugResetPurchase()
                            dismiss()
                            ToastCenter.show("Purchase reset")
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .tint(.black)
                        .disabled(busy)
                        .accessibilityIdentifier("paywall_remove_purchase")
                    }
                    #endif
                offer
                    .frame(maxWidth: 440)
                    .padding(.horizontal, geometry.size.width < 720 ? 16 : 24)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .overlay {
            if !toast.isEmpty {
                Text(toast)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 20)
                    .allowsHitTesting(false)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            Analytics.event("paywall_shown", ["source": source])
            Task { await purchases.loadProduct() }
        }
        .onDisappear {
            if !didConvert { Analytics.event("paywall_dismissed", ["source": source]) }
        }
    }

    private var offer: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                benefits(compact: false)
                checkout
            }
            VStack(spacing: 0) {
                benefits(compact: true)
                checkout
            }
            VStack(spacing: 0) {
                ScrollView { benefits(compact: true) }.frame(minHeight: 64, idealHeight: 64)
                checkout.fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                benefits(compact: true)
                checkout
            }
        }
        .foregroundStyle(.white)
    }

    private func benefits(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Text("Drawing Cartoons PRO")
                .font(compact ? .title3.bold() : .title2.bold())
                .accessibilityAddTraits(.isHeader)
            if !compact {
                Text("Make longer cartoons. Keep everything you create.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
            }
            SkeletonChrome.bonesAccent.frame(width: 36, height: 3)
                .padding(.vertical, compact ? 2 : 6)
            Group {
                Text("No logo at the end of your videos")
                Text("Unlimited export length")
                Text("Unlimited saved projects")
                Text("Unlimited custom items")
            }
            .font(compact ? .subheadline : .body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, compact ? 12 : 24)
    }

    private var checkout: some View {
        VStack(spacing: 0) {
            if purchases.isPro {
                Text("Drawing Cartoons PRO Unlocked")
                    .font(.headline)
                    .foregroundStyle(SkeletonChrome.boneNew)
                    .accessibilityIdentifier("paywall_unlocked")
            } else {
                Button {
                    Task { await buy() }
                } label: {
                    HStack(spacing: 8) {
                        if purchases.isPurchasing || purchases.isLoadingProduct {
                            ProgressView().tint(.black).controlSize(.small)
                        }
                        Text(buyLabel).font(.headline)
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(SkeletonChrome.boneNew, in: Capsule())
                }
                .disabled(busy || purchases.isLoadingProduct)
                .accessibilityIdentifier("paywall_buy")
                Text("One-time purchase. No subscription.")
                    .font(.footnote.weight(.medium))
                    .padding(.top, 7)
            }
            HStack(spacing: 24) {
                if !purchases.isPro {
                    Button {
                        Task { await restore() }
                    } label: {
                        Text(purchases.isRestoring ? "Restoring…" : "Restore Purchases")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("paywall_restore")
                }
                Button("Privacy Policy") { UIApplication.shared.open(AppSettings.privacyPolicyURL) }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("paywall_privacy_policy")
            }
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.72))
        }
        .multilineTextAlignment(.center)
        .buttonStyle(.plain)
    }

    private var buyLabel: String {
        if let price = purchases.product?.displayPrice { return "Unlock Pro — \(price)" }
        return purchases.isLoadingProduct ? "Loading price…" : "Retry loading price"
    }

    private func buy() async {
        guard purchases.product != nil else {
            await purchases.loadProduct()
            if purchases.product == nil { showToast("Price unavailable. Check your connection and try again.") }
            return
        }
        switch await purchases.purchase(source: source) {
        case .purchased: finish("Pro unlocked!")
        case .pending: finish("Purchase is pending approval")
        case .cancelled: break
        case .failed(let message): showToast(message)
        }
    }

    private func restore() async {
        switch await purchases.restore() {
        case .restored: finish("Pro unlocked!")
        case .notFound: showToast("No previous purchase found")
        case .cancelled: break
        case .failed(let message): showToast(message)
        }
    }

    private func finish(_ message: String) {
        didConvert = true
        dismiss()
        ToastCenter.show(message)
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == text { toast = "" }
        }
    }
}

private struct RiderPreview: UIViewRepresentable {
    let playing: Bool

    func makeUIView(context: Context) -> RiderView { RiderView() }

    func updateUIView(_ view: RiderView, context: Context) {
        view.setPlaying(playing)
    }

    static func dismantleUIView(_ view: RiderView, coordinator: ()) {
        view.setPlaying(false)
    }

    final class RiderView: UIView {
        private let video = AVPlayerLayer()
        private var looper: AVPlayerLooper?

        override init(frame: CGRect) {
            super.init(frame: frame)
            guard let poster = UIImage(named: "cucumber_ride") else {
                fatalError("Missing cucumber_ride.png")
            }
            layer.contents = poster.cgImage
            layer.contentsGravity = .resizeAspect
            layer.addSublayer(video)
        }

        required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

        override func layoutSubviews() {
            super.layoutSubviews()
            video.frame = bounds
        }

        func setPlaying(_ playing: Bool) {
            guard playing else {
                video.player?.pause()
                video.player = nil
                looper = nil
                return
            }
            guard video.player == nil else { return }
            guard let url = Bundle.main.url(forResource: "cucumber_ride", withExtension: "mp4") else {
                fatalError("Missing cucumber_ride.mp4")
            }
            let player = AVQueuePlayer()
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            video.player = player
            player.play()
        }
    }
}
