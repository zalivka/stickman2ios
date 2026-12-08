import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// App settings. Chrome matches `EditPointDialog` (`doc/good_dialog.md`).
struct AppSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showOnionSkeleton: Bool
    @State private var skeletonColorRGB: Int
    @State private var showingSkeletonColorPicker = false
    @State private var showingFileImporter = false
    @State private var showingPaywall = false
    @State private var toast = ""
    #if DEBUG
    @State private var ignoreBmSample: Bool
    @State private var monetizationEnabled: Bool
    @State private var exportOutroLogo: Bool
    @State private var limitProjectSlots: Bool
    #endif
    /// When set, a DEBUG-only Tutorial button discards the current scene and
    /// replays the intro. Nil (e.g. item editor) hides the button entirely.
    let onTutorial: (() -> Void)?

    init(onTutorial: (() -> Void)? = nil) {
        _showOnionSkeleton = State(initialValue: AppSettings.showOnionSkeleton)
        _skeletonColorRGB = State(initialValue: AppSettings.skeletonColorRGB)
        #if DEBUG
        _ignoreBmSample = State(initialValue: AppSettings.ignoreBmSample)
        _monetizationEnabled = State(initialValue: AppSettings.monetizationEnabled)
        _exportOutroLogo = State(initialValue: AppSettings.exportOutroLogo)
        _limitProjectSlots = State(initialValue: AppSettings.limitProjectSlots)
        #endif
        self.onTutorial = onTutorial
    }

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            formBody
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .overlay {
            if !toast.isEmpty {
                Text(toast)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.78))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: Self.importContentTypes,
            allowsMultipleSelection: false,
            onCompletion: handleFileImport
        )
        .sheet(isPresented: $showingPaywall, onDismiss: {
            #if DEBUG
            exportOutroLogo = AppSettings.exportOutroLogo
            limitProjectSlots = AppSettings.limitProjectSlots
            #endif
        }) {
            PaywallSheet(source: "settings")
        }
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                backButton
                VStack(alignment: .leading, spacing: 1) {
                    Text("App settings")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(Self.buildCaption)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                applyButton
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }

    private var backButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }

    private var applyButton: some View {
        Button {
            AppSettings.showOnionSkeleton = showOnionSkeleton
            AppSettings.skeletonColorRGB = skeletonColorRGB
            #if DEBUG
            AppSettings.ignoreBmSample = ignoreBmSample
            AppSettings.monetizationEnabled = monetizationEnabled
            AppSettings.exportOutroLogo = exportOutroLogo
            AppSettings.limitProjectSlots = limitProjectSlots
            Analytics.refreshSuperProperties()
            #endif
            dismiss()
        } label: {
            Text("Apply")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.black)
                .frame(minWidth: 72)
                .padding(.vertical, 8)
                .background(Self.applyGreen)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Apply")
    }

    private var formBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                #if DEBUG
                Text("Debug")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(SkeletonChrome.toolLabel)
                    .textCase(.uppercase)
                ignoreBmSampleCard
                monetizationEnabledCard
                if monetizationEnabled {
                    exportOutroLogoCard
                    limitProjectSlotsCard
                    resetPurchaseCard
                }
                if onTutorial != nil {
                    tutorialCard
                }
                #endif
                Text("Editor")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(SkeletonChrome.toolLabel)
                    .textCase(.uppercase)
                if AppSettings.monetizationEnabled {
                    proUnlockCard
                }
                onionSkeletonCard
                skeletonColorCard
                importCard
                privacyCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
    }

    private var onionSkeletonCard: some View {
        Button {
            showOnionSkeleton.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color(red: 0xCC / 255, green: 0xCC / 255, blue: 0xCC / 255))
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Onion skeleton")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Show gray skeleton of previous frame")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: showOnionSkeleton ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(showOnionSkeleton ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Onion skeleton")
        .accessibilityAddTraits(showOnionSkeleton ? [.isSelected] : [])
    }

    private var skeletonColorCard: some View {
        let isCustom = skeletonColorRGB != AppSettings.defaultSkeletonColorRGB
        return HStack(alignment: .center, spacing: 12) {
            Button {
                showingSkeletonColorPicker = true
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    Circle()
                        .fill(AppSettings.color(fromRGB: skeletonColorRGB))
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.25), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Color of skeletons")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(AppSettings.hexString(fromRGB: skeletonColorRGB))
                            .font(.system(size: 13).monospaced())
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Color of skeletons")

            if isCustom {
                Button {
                    skeletonColorRGB = AppSettings.defaultSkeletonColorRGB
                } label: {
                    Text("Reset")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reset skeleton color")
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCustom ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
        )
        .sheet(isPresented: $showingSkeletonColorPicker) {
            FlexColorPickerSheet(initial: AppSettings.uiColor(fromRGB: skeletonColorRGB)) { picked in
                if let rgb = AppSettings.rgb(from: picked) {
                    skeletonColorRGB = rgb
                }
                showingSkeletonColorPicker = false
            }
        }
    }

    private var importCard: some View {
        Button {
            showingFileImporter = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(SkeletonChrome.drawAccent)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Import file")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Import a scene (.ats), item (.ati), or pack (.atp)")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: "folder")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Import file")
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            showToast(error.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else { return }
            Task { @MainActor in
                showToast(await IncomingFile.importURL(url))
            }
        }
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

    private static var importContentTypes: [UTType] {
        var types: [UTType] = [
            UTType(exportedAs: "zalivka.animation.ats"),
            UTType(exportedAs: "zalivka.animation.ati"),
            UTType(exportedAs: "zalivka.animation.atp"),
        ]
        for ext in [SceneSaver.ext, CustomItems.ext, InstalledPacks.ext] {
            if let tagType = UTType(filenameExtension: ext), !types.contains(tagType) {
                types.append(tagType)
            }
        }
        types.append(contentsOf: [.data, .item])
        return types
    }

    private var privacyCard: some View {
        Button {
            UIApplication.shared.open(AppSettings.privacyPolicyURL)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color(red: 0x99 / 255, green: 0x99 / 255, blue: 0x99 / 255))
                    .frame(width: 18, height: 18)
                Text("Privacy Policy")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Privacy Policy")
    }

    private var proUnlockCard: some View {
        let isPro = AppSettings.isPro
        let cardContent = HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(SkeletonChrome.boneNew)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(isPro ? "Drawing Cartoons PRO — Unlocked" : "Unlock Pro / Restore Purchases")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(isPro ? "Full version active on this device" : "Remove watermark & unlock unlimited projects, items, and exports")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            Spacer(minLength: 8)
            Image(systemName: isPro ? "checkmark.seal.fill" : "crown.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isPro ? SkeletonChrome.boneNew : .white)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        return Button {
            showingPaywall = true
        } label: {
            cardContent
        }
        .buttonStyle(.plain)
        #if !DEBUG
        .disabled(isPro)
        #endif
        .accessibilityLabel(isPro ? "Drawing Cartoons PRO Unlocked" : "Unlock Pro or Restore Purchases")
    }

    #if DEBUG
    private var ignoreBmSampleCard: some View {
        Button {
            ignoreBmSample.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ignore bm sample")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Draw the main picture and skip the 2× sidecar, like an old app")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: ignoreBmSample ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(ignoreBmSample ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ignore bm sample")
        .accessibilityAddTraits(ignoreBmSample ? [.isSelected] : [])
    }

    private var monetizationEnabledCard: some View {
        Button {
            monetizationEnabled.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Monetization & limits")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Turn off to make the app completely free with no restrictions")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: monetizationEnabled ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(monetizationEnabled ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Monetization & limits")
        .accessibilityAddTraits(monetizationEnabled ? [.isSelected] : [])
    }

    private var exportOutroLogoCard: some View {
        Button {
            exportOutroLogo.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Export outro logo")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Append \(AppSettings.defaultExportOutroSeconds)s logo slate to the end of exported videos")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: exportOutroLogo ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(exportOutroLogo ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Export outro logo")
        .accessibilityAddTraits(exportOutroLogo ? [.isSelected] : [])
    }

    private var limitProjectSlotsCard: some View {
        Button {
            limitProjectSlots.toggle()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Limit slots")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Cap saved scenes (\(AppSettings.defaultMaxProjectSlots)) and custom items (\(AppSettings.defaultMaxCustomItems))")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: limitProjectSlots ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(limitProjectSlots ? Color.white.opacity(0.12) : Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Limit project slots")
        .accessibilityAddTraits(limitProjectSlots ? [.isSelected] : [])
    }

    private var resetPurchaseCard: some View {
        Button {
            Purchases.shared.debugResetPurchase()
            exportOutroLogo = AppSettings.exportOutroLogo
            limitProjectSlots = AppSettings.limitProjectSlots
            toast = "App purchase state reset"
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Reset purchase")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Clear Pro unlock for testing; keeps StoreKit's local test transaction")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reset purchase")
    }

    /// DEBUG only: discards the current scene and replays the intro tutorial.
    /// Visible only when the presenter supplies `onTutorial` (scene editor).
    private var tutorialCard: some View {
        Button {
            AppSettings.showOnionSkeleton = showOnionSkeleton
            AppSettings.skeletonColorRGB = skeletonColorRGB
            AppSettings.ignoreBmSample = ignoreBmSample
            AppSettings.monetizationEnabled = monetizationEnabled
            AppSettings.exportOutroLogo = exportOutroLogo
            AppSettings.limitProjectSlots = limitProjectSlots
            Analytics.refreshSuperProperties()
            onTutorial?()
            dismiss()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tutorial")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Discard current scene and replay the intro")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Image(systemName: "play.circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tutorial")
    }
    #endif

    /// `1.0 (5) · DEBUG`. Missing plist versions are a broken install.
    private static let buildCaption: String = {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !name.isEmpty
        else {
            fatalError("AppSettingsSheet missing CFBundleShortVersionString")
        }
        let code = XMLWrite.versionCode()
        #if DEBUG
        let mode = "DEBUG"
        #else
        let mode = "RELEASE"
        #endif
        return "\(name) (\(code)) · \(mode)"
    }()

    private static let applyGreen = Color(red: 0x99 / 255, green: 0xc9 / 255, blue: 0x3c / 255)
}
