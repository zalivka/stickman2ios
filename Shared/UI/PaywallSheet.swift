import SwiftUI
import UIKit

/// Visual-only $9.99 one-time Pro upgrade sheet (`docs/ios_monetization.md`, `doc/good_dialog.md`).
struct PaywallSheet: View {
    let source: String
    @Environment(\.dismiss) private var dismiss
    @State private var didAct = false

    private static let proProductId = "zalivka.animation.pro"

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
                VStack(alignment: .leading, spacing: 14) {
                    heroHeader
                    Text("Included in Pro")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SkeletonChrome.toolLabel)
                        .textCase(.uppercase)
                        .padding(.top, 4)
                    ForEach(Self.perks) { perk in
                        perkCard(perk)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 20)
            }
            footerBar
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            Analytics.event("paywall_shown", ["source": source])
        }
        .onDisappear {
            if !didAct {
                Analytics.event("paywall_dismissed", ["source": source])
            }
        }
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton {
                    dismiss()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Drawing Cartoons PRO")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("One-time purchase · No subscription")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }

    private var heroHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(uiImage: Self.appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Color.white.opacity(0.2), lineWidth: 1)
                )
            VStack(alignment: .leading, spacing: 4) {
                Text("Unlock Full Version")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text("Pay once, own forever on all your iOS devices.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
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
        VStack(spacing: 10) {
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
            HStack(spacing: 12) {
                #if DEBUG
                Button {
                    didAct = true
                    AppSettings.exportOutroLogo = true
                    AppSettings.limitProjectSlots = true
                    Analytics.refreshSuperProperties()
                    NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
                    NotificationCenter.default.post(name: .customItemsDidChange, object: nil)
                    dismiss()
                    ToastCenter.show("Dummy: Purchase removed")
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
                .accessibilityIdentifier("paywall_remove_purchase")
                #endif

                Button {
                    didAct = true
                    #if DEBUG
                    AppSettings.exportOutroLogo = false
                    AppSettings.limitProjectSlots = false
                    Analytics.refreshSuperProperties()
                    NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
                    NotificationCenter.default.post(name: .customItemsDidChange, object: nil)
                    Analytics.event("purchase_restored", ["found": true])
                    #else
                    Analytics.event("purchase_restored", ["found": false])
                    #endif
                    dismiss()
                    ToastCenter.show("Dummy: Restore Purchases")
                } label: {
                    Text("Restore Purchases")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.8))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.1))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("paywall_restore")

                Button {
                    didAct = true
                    Analytics.event("purchase_started", [
                        "product_id": Self.proProductId,
                        "source": source
                    ])
                    #if DEBUG
                    AppSettings.exportOutroLogo = false
                    AppSettings.limitProjectSlots = false
                    Analytics.refreshSuperProperties()
                    NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
                    NotificationCenter.default.post(name: .customItemsDidChange, object: nil)
                    Analytics.event("purchased", [
                        "product_id": Self.proProductId,
                        "source": source
                    ])
                    #endif
                    dismiss()
                    ToastCenter.show("Dummy purchase: $9.99 Unlock Pro")
                } label: {
                    HStack(spacing: 8) {
                        Text("Unlock Pro — $9.99")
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
                .accessibilityIdentifier("paywall_buy")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(SkeletonChrome.pane)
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
