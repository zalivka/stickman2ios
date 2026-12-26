import SwiftUI
import UIKit

/// Settings → About. Android `About` activity: app icon, version, author and credits.
struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    thanks
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton { dismiss() }
                Text("About")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(decorative: Self.appIcon, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(width: 80, height: 80)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Self.iconBackground)
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Drawing Cartoons 2")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text(AppSettings.versionCaption)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))
                Button {
                    UIApplication.shared.open(AppSettings.supportEmailURL)
                } label: {
                    Text("Created by Zalivka Mobile")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SkeletonChrome.boneNew)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Created by Zalivka Mobile. Email support")
            }
            Spacer(minLength: 0)
        }
    }

    private var thanks: some View {
        Text("Special thanks to St. Yellow, Wizeo, Selyan, R_Escapiil, LordRemmi and many others")
            .font(.system(size: 16))
            .foregroundStyle(Color.white.opacity(0.9))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let iconBackground = Color(red: 48 / 255, green: 59 / 255, blue: 73 / 255)

    private static let appIcon: CGImage = {
        guard let url = Bundle.main.url(forResource: "outro_app_icon", withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: "outro_app_icon", withExtension: "png")
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("AboutSheet missing chrome/outro_app_icon.png")
        }
        do {
            return PNGImage.cgImage(from: try Data(contentsOf: url), name: "chrome/outro_app_icon.png")
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("AboutSheet could not read \(url.path): \(error)")
        }
    }()
}
