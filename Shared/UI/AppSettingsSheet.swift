import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings sheet. Top bar matches `EditPointDialog` (`doc/good_dialog.md`).
/// Each section is one group of hairline rows.
struct AppSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showOnionSkeleton: Bool
    @State private var skeletonColorRGB: Int
    @State private var showingSkeletonColorPicker = false
    @State private var showingFileImporter = false
    @State private var importPaywall = ImportPaywallPresenter()
    @State private var showingInstalledPacks = false
    @State private var showingAbout = false
    @State private var installedPackCount = InstalledPacks.count()
    @State private var paywallTrigger: PaywallTrigger?
    @State private var toast = ""
    #if DEBUG
    @State private var showingAdvancement = false
    @State private var ignoreBmSample: Bool
    @State private var monetizationEnabled: Bool
    @State private var exportOutroLogo: Bool
    @State private var limitProjectSlots: Bool
    @State private var simulateNewInstallCohort: Bool
    #endif
    /// When set, a DEBUG-only Tutorial row discards the current scene and
    /// replays the intro. Nil (e.g. item editor) hides the row entirely.
    let onTutorial: (() -> Void)?

    init(onTutorial: (() -> Void)? = nil) {
        _showOnionSkeleton = State(initialValue: AppSettings.showOnionSkeleton)
        _skeletonColorRGB = State(initialValue: AppSettings.skeletonColorRGB)
        #if DEBUG
        _ignoreBmSample = State(initialValue: AppSettings.ignoreBmSample)
        _monetizationEnabled = State(initialValue: AppSettings.monetizationEnabled)
        _exportOutroLogo = State(initialValue: AppSettings.exportOutroLogo)
        _limitProjectSlots = State(initialValue: AppSettings.limitProjectSlots)
        _simulateNewInstallCohort = State(initialValue: !FreeLimits.isEarlyAdopter)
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
        .background(ImportPaywallPresenter.Anchor(presenter: importPaywall))
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: Self.importContentTypes,
            allowsMultipleSelection: false,
            onCompletion: handleFileImport
        )
        .onReceive(NotificationCenter.default.publisher(for: .installedPacksDidChange)) { _ in
            installedPackCount = InstalledPacks.count()
        }
        .sheet(isPresented: $showingInstalledPacks, onDismiss: {
            installedPackCount = InstalledPacks.count()
        }) {
            InstalledPacksSheet()
        }
        .sheet(isPresented: $showingAbout) {
            AboutSheet()
        }
        #if DEBUG
        .onChange(of: Purchases.shared.isPro) { _, _ in
            exportOutroLogo = AppSettings.exportOutroLogo
            limitProjectSlots = AppSettings.limitProjectSlots
        }
        #endif
        .sheet(item: $paywallTrigger) { trigger in
            PaywallSheet(trigger: trigger)
        }
        .sheet(isPresented: $showingSkeletonColorPicker) {
            FlexColorPickerSheet(initial: AppSettings.uiColor(fromRGB: skeletonColorRGB)) { picked in
                if let rgb = AppSettings.rgb(from: picked) {
                    skeletonColorRGB = rgb
                }
                showingSkeletonColorPicker = false
            }
        }
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                backButton
                Text("Settings")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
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
            commit()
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

    private func commit() {
        AppSettings.showOnionSkeleton = showOnionSkeleton
        AppSettings.skeletonColorRGB = skeletonColorRGB
        #if DEBUG
        AppSettings.ignoreBmSample = ignoreBmSample
        AppSettings.monetizationEnabled = monetizationEnabled
        AppSettings.exportOutroLogo = exportOutroLogo
        AppSettings.limitProjectSlots = limitProjectSlots
        Records.debugEarlyAdopterOverride = !simulateNewInstallCohort
        Analytics.refreshSuperProperties()
        #endif
    }

    private var formBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Editor") {
                    editorGroup
                }
                #if DEBUG
                section("Debug") {
                    debugGroup
                }
                #endif
                versionFooter
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(SkeletonChrome.toolLabel)
                .textCase(.uppercase)
            content()
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var editorGroup: some View {
        VStack(spacing: 0) {
            if AppSettings.monetizationEnabled {
                proRow(divider: true)
            }
            switchRow("Onion skeleton", isOn: $showOnionSkeleton, divider: true)
            skeletonColorRow(divider: true)
            linkRow(
                "Import",
                systemImage: "chevron.right",
                accessibilityLabel: "Import .ats, .ati, or .atp",
                divider: true
            ) {
                showingFileImporter = true
            }
            if installedPackCount > 0 {
                installedPacksRow(divider: true)
            }
            linkRow(
                "Privacy Policy",
                systemImage: "arrow.up.right",
                accessibilityLabel: "Privacy Policy",
                divider: true
            ) {
                UIApplication.shared.open(AppSettings.privacyPolicyURL)
            }
            linkRow(
                "About",
                systemImage: "chevron.right",
                accessibilityLabel: "About",
                divider: false
            ) {
                showingAbout = true
            }
        }
    }

    #if DEBUG
    private var debugGroup: some View {
        let showTutorial = onTutorial != nil
        return VStack(spacing: 0) {
            if FeatureFlags.frameNavigationHints {
                linkRow("User Advancement", systemImage: "chevron.right", accessibilityLabel: "User Advancement", divider: true) {
                    showingAdvancement = true
                }
                .sheet(isPresented: $showingAdvancement) {
                    UserAdvancementDebugSheet()
                }
            }
            switchRow("Ignore bm sample", isOn: $ignoreBmSample, divider: true)
            switchRow(
                "Monetization",
                isOn: $monetizationEnabled,
                divider: monetizationEnabled || showTutorial
            )
            if monetizationEnabled {
                switchRow("Outro logo", isOn: $exportOutroLogo, indent: 16, divider: true)
                switchRow(
                    "1.7+ limits",
                    detail: simulateNewInstallCohort ? "30f, 3/3/3" : "∞f, 6/6, ∞ packs",
                    isOn: $simulateNewInstallCohort,
                    indent: 16,
                    divider: true
                )
                switchRow(
                    "Slot limits",
                    detail: simulateNewInstallCohort
                        ? "3 scenes, 3 items, 3 packs"
                        : "6 scenes, 6 items",
                    isOn: $limitProjectSlots,
                    indent: 16,
                    divider: true
                )
                linkRow(
                    "Reset purchase",
                    systemImage: "chevron.right",
                    accessibilityLabel: "Reset purchase",
                    indent: 16,
                    divider: showTutorial
                ) {
                    Purchases.shared.debugResetPurchase()
                    exportOutroLogo = AppSettings.exportOutroLogo
                    limitProjectSlots = AppSettings.limitProjectSlots
                    toast = "App purchase state reset"
                }
            }
            if showTutorial {
                tutorialRow
            }
        }
    }

    private var tutorialRow: some View {
        row(divider: false) {
            Button {
                commit()
                onTutorial?()
                dismiss()
            } label: {
                inset {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Replay tutorial")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("Discards the current scene")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Replay tutorial. Discards the current scene")
        }
    }
    #endif

    private func installedPacksRow(divider: Bool) -> some View {
        #if DEBUG
        let maxPacks: Int? = (monetizationEnabled && limitProjectSlots && simulateNewInstallCohort) ? 3 : nil
        #else
        let maxPacks = AppSettings.limitProjectSlots ? FreeLimits.maxInstalledPacks : nil
        #endif
        let isFull = maxPacks.map { installedPackCount >= $0 } ?? false
        let countText = maxPacks.map { "\(installedPackCount) / \($0)" } ?? "\(installedPackCount)"
        return row(divider: divider) {
            Button {
                showingInstalledPacks = true
            } label: {
                inset {
                    HStack(spacing: 12) {
                        Text("Installed packs")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(countText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFull ? Self.limitRed : Color.white.opacity(0.55))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Installed packs, \(countText)")
        }
    }

    private func proRow(divider: Bool) -> some View {
        let isPro = AppSettings.isPro
        return row(divider: divider) {
            proButton(isPro: isPro)
        }
    }

    private func proButton(isPro: Bool) -> some View {
        let button = Button {
            paywallTrigger = .settings
        } label: {
            inset {
                HStack(spacing: 12) {
                    Text("Pro")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 8)
                    Text(isPro ? "Unlocked" : "Restore")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isPro ? SkeletonChrome.boneNew : .white)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPro ? "Pro unlocked" : "Pro, restore purchases")
        #if DEBUG
        return button
        #else
        return button.disabled(isPro)
        #endif
    }

    private func skeletonColorRow(divider: Bool) -> some View {
        let isCustom = skeletonColorRGB != AppSettings.defaultSkeletonColorRGB
        let hex = AppSettings.hexString(fromRGB: skeletonColorRGB)
        return row(divider: divider) {
            HStack(spacing: 0) {
                Button {
                    showingSkeletonColorPicker = true
                } label: {
                    inset(trailing: isCustom ? 8 : 16) {
                        HStack(spacing: 8) {
                            Text("Skeleton color")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Circle()
                                .fill(AppSettings.color(fromRGB: skeletonColorRGB))
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                            Text(hex)
                                .font(.system(size: 13).monospaced())
                                .foregroundStyle(Color.white.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skeleton color, \(hex)")

                if isCustom {
                    Button {
                        skeletonColorRGB = AppSettings.defaultSkeletonColorRGB
                    } label: {
                        Text("Reset")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.trailing, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset skeleton color")
                }
            }
        }
    }

    private func switchRow(
        _ title: String,
        detail: String? = nil,
        isOn: Binding<Bool>,
        indent: CGFloat = 0,
        divider: Bool
    ) -> some View {
        row(indent: indent, divider: divider) {
            Toggle(isOn: isOn) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let detail {
                        Spacer(minLength: 8)
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .lineLimit(1)
                            .layoutPriority(-1)
                    }
                }
                .padding(.leading, 16 + indent)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .toggleStyle(.switch)
            .tint(SkeletonChrome.boneNew)
            .padding(.trailing, 16)
        }
    }

    private func linkRow(
        _ title: String,
        systemImage: String,
        accessibilityLabel: String,
        indent: CGFloat = 0,
        divider: Bool,
        action: @escaping () -> Void
    ) -> some View {
        row(indent: indent, divider: divider) {
            Button(action: action) {
                inset(indent: indent) {
                    HStack(spacing: 12) {
                        Text(title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: systemImage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
        }
    }

    private func inset<Content: View>(
        indent: CGFloat = 0,
        trailing: CGFloat = 16,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(.leading, 16 + indent)
            .padding(.trailing, trailing)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
    }

    private func row<Content: View>(
        indent: CGFloat = 0,
        divider: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .overlay(alignment: .bottom) {
                if divider {
                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 1)
                        .padding(.leading, 16 + indent)
                }
            }
    }

    private var versionFooter: some View {
        HStack(spacing: 16) {
            Text(AppSettings.versionCaption)
            Text(Self.modeCaption)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Color.white.opacity(0.55))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            showToast(error.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else { return }
            Task { @MainActor in
                switch await IncomingFile.importURL(url) {
                case .imported(let message), .failed(let message):
                    installedPackCount = InstalledPacks.count()
                    showToast(message)
                case .limitReached(let trigger, let message):
                    importPaywall.present(trigger, fallback: message)
                }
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

    private static let modeCaption: String = {
        #if DEBUG
        "DEBUG"
        #else
        "RELEASE"
        #endif
    }()

    private static let applyGreen = Color(red: 0x99 / 255, green: 0xc9 / 255, blue: 0x3c / 255)
    private static let limitRed = Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255)
}

private struct InstalledPacksSheet: View {
    private struct Archive {
        let url: URL
        let name: String
        let title: String
        let detail: String

        init(url: URL) {
            self.url = url
            name = url.deletingPathExtension().lastPathComponent
            if name != Pack.customName, let pack = Manifest.shared.pack(named: name) {
                title = pack.title
                detail = "\(name) · \(pack.items.count) items"
            } else {
                title = url.lastPathComponent
                detail = "Could not load pack"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var userPacks: [Archive] = []
    @State private var pendingDelete: Archive?
    @State private var paywallTrigger: PaywallTrigger?
    @State private var toast = ""

    private var maxPacks: Int? {
        AppSettings.limitProjectSlots ? FreeLimits.maxInstalledPacks : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let maxPacks {
                        HStack(spacing: 8) {
                            Text("IMPORTED PACKS")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(SkeletonChrome.toolLabel)
                            Spacer(minLength: 8)
                            Text("\(userPacks.count) / \(maxPacks) FREE")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(
                                    userPacks.count >= maxPacks
                                        ? Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255)
                                        : Color.white.opacity(0.62)
                                )
                        }
                    }

                    if userPacks.isEmpty {
                        Text("No imported packs installed.")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .padding(.vertical, 12)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(userPacks.enumerated()), id: \.element.url) { idx, pack in
                                packRow(pack, divider: idx < userPacks.count - 1)
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if let maxPacks, userPacks.count >= maxPacks {
                        Button {
                            paywallTrigger = .packLimit(used: userPacks.count, max: maxPacks, origin: "settings")
                        } label: {
                            Text("Unlock Pro for unlimited packs")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(SkeletonChrome.boneNew, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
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
        .onAppear(perform: reloadPacks)
        .onReceive(NotificationCenter.default.publisher(for: .installedPacksDidChange)) { _ in
            pendingDelete = nil
            reloadPacks()
        }
        .sheet(item: $paywallTrigger) { trigger in
            PaywallSheet(trigger: trigger)
        }
        .alert(
            "Delete \(pendingDelete?.title ?? "")?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { pack in
            Button("Delete", role: .destructive) { deletePack(pack) }
            Button("Cancel", role: .cancel) {}
        } message: { pack in
            Text("Removes \(pack.url.lastPathComponent) from this device.")
        }
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton { dismiss() }
                Text("Installed Packs")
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

    private func packRow(_ pack: Archive, divider: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(pack.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                pendingDelete = pack
            } label: {
                Text("Delete")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0xF2 / 255, green: 0x74 / 255, blue: 0x74 / 255))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(pack.title)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .overlay(alignment: .bottom) {
            if divider {
                Rectangle()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 1)
                    .padding(.leading, 16)
            }
        }
    }

    private func reloadPacks() {
        userPacks = InstalledPacks.archives().map(Archive.init(url:))
    }

    private func deletePack(_ pack: Archive) {
        Task {
            do {
                try InstalledPacks.delete(pack.url)
                ThumbCache.drop(packName: pack.name)
                _ = await Manifest.shared.requestRemoveUserPack(pack.name)
                NotificationCenter.default.post(name: .installedPacksDidChange, object: nil)
                showToast("Pack deleted")
            } catch {
                showToast(ItemLoadError.text(error))
            }
        }
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == text {
                toast = ""
            }
        }
    }
}
