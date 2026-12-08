import StoreKit
import SwiftUI
import UIKit

/// One-time Pro upgrade sheet (`docs/ios_monetization.md`, `doc/good_dialog.md`).
struct PaywallSheet: View {
    let source: String
    @Environment(\.dismiss) private var dismiss
    @State private var didConvert = false
    @State private var toast = ""
    private let purchases = Purchases.shared

    private struct Perk: Identifiable {
        let id: String
        let icon: String
        let accent: Color
        let title: String
        let subtitle: String
    }

    private static let perks: [Perk] = [
        Perk(
            id: "no_watermark",
            icon: "sparkles.tv",
            accent: SkeletonChrome.bonesAccent,
            title: "No Watermark Slate",
            subtitle: "Export clean videos without the 3-second end logo"
        ),
        Perk(
            id: "unlimited_export",
            icon: "film.stack",
            accent: SkeletonChrome.boneNew,
            title: "Unlimited Export Length",
            subtitle: "Export movies longer than \(AppSettings.defaultMaxExportKeyframes) keyframes"
        ),
        Perk(
            id: "unlimited_projects",
            icon: "folder.fill.badge.plus",
            accent: SkeletonChrome.drawAccent,
            title: "Unlimited Saved Projects",
            subtitle: "Save more than \(AppSettings.defaultMaxProjectSlots) scenes in your library"
        ),
        Perk(
            id: "unlimited_items",
            icon: "figure.walk.motion",
            accent: SkeletonChrome.bonesAccent,
            title: "Unlimited Custom Items",
            subtitle: "Create and save more than \(AppSettings.defaultMaxCustomItems) custom items"
        )
    ]

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Self.perks) { perk in
                        perkCard(perk)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 14)
            }
            footerBar
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .overlay {
            if !toast.isEmpty {
                Text(toast)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 84)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            Analytics.event("paywall_shown", ["source": source])
            Task {
                await purchases.loadProduct()
            }
        }
        .onDisappear {
            if !didConvert {
                Analytics.event("paywall_dismissed", ["source": source])
            }
        }
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BackCircleButton {
                    dismiss()
                }
                Image(uiImage: Self.appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.2), lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text("Unlock Full Version")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("One-time purchase · No subscription · Own forever")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    UIApplication.shared.open(AppSettings.privacyPolicyURL)
                } label: {
                    Text("Privacy Policy")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .underline()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("paywall_privacy_policy")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }

    private func perkCard(_ perk: Perk) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(perk.accent.opacity(0.2))
                    .frame(width: 34, height: 34)
                Image(systemName: perk.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(perk.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(perk.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(perk.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            Spacer(minLength: 8)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(SkeletonChrome.boneNew)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    private var footerBar: some View {
        let busy = purchases.isPurchasing || purchases.isRestoring
        let unlocked = purchases.isPro
        let buyLabel: String = {
            if let displayPrice = purchases.product?.displayPrice {
                return "Unlock Pro — \(displayPrice)"
            }
            return purchases.isLoadingProduct ? "Loading price…" : "Unlock Pro"
        }()
        return VStack(spacing: 10) {
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
            HStack(spacing: 12) {
                #if DEBUG
                Button {
                    didConvert = true
                    purchases.debugResetPurchase()
                    dismiss()
                    ToastCenter.show("Purchase reset")
                } label: {
                    Text("Remove purchase")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            Capsule()
                                .fill(Color.orange.opacity(0.15))
                        )
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("paywall_remove_purchase")
                #endif

                if unlocked {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text("Drawing Cartoons PRO Unlocked")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        Capsule()
                            .fill(SkeletonChrome.boneNew)
                    )
                    .accessibilityIdentifier("paywall_unlocked")
                } else {
                    Button {
                        Task {
                            switch await purchases.restore() {
                            case .restored:
                                didConvert = true
                                dismiss()
                                ToastCenter.show("Pro unlocked!")
                            case .notFound:
                                showToast("No previous purchase found")
                            case .cancelled:
                                break
                            case .failed(let message):
                                showToast(message)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if purchases.isRestoring {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            Text("Restore Purchases")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.8))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.1))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityIdentifier("paywall_restore")

                    Button {
                        Task {
                            let outcome = await purchases.purchase(source: source)
                            switch outcome {
                            case .purchased:
                                didConvert = true
                                dismiss()
                                ToastCenter.show("Pro unlocked!")
                            case .pending:
                                didConvert = true
                                dismiss()
                                ToastCenter.show("Purchase is pending approval")
                            case .cancelled:
                                break
                            case .failed(let message):
                                showToast(message)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if purchases.isPurchasing {
                                ProgressView()
                                    .tint(.black)
                                    .controlSize(.small)
                            }
                            Text(buyLabel)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.black)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            Capsule()
                                .fill(SkeletonChrome.boneNew)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityIdentifier("paywall_buy")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(SkeletonChrome.pane)
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == text {
                toast = ""
            }
        }
    }

    private static let appIcon: UIImage = {
        guard let url = Bundle.main.url(forResource: "outro_app_icon", withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: "outro_app_icon", withExtension: "png")
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("PaywallSheet missing chrome/outro_app_icon.png")
        }
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data)
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("PaywallSheet unreadable chrome/outro_app_icon.png")
        }
        return image
    }()
}
