import Kingfisher
import SwiftUI

struct SavedScenesScreen: View {
    var body: some View {
        NavigationStack {
            LandingProjectsGrid()
                .navigationTitle("Saved Scenes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(LandingScreen.rail, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .analyticsScreen("saved_scenes")
    }
}

/// Android `newlanding` SavedFragment: recovery, user projects, then demos.
struct LandingProjectsGrid: View {
    /// The landing owns scene navigation so every creation tool shares one opener.
    var onOpen: ((SavedScenes.Item) -> Void)?
    var versionName: String?
    var showUnlockPro = false
    var onOpenSettings: (() -> Void)?
    var onUnlockPro: (() -> Void)?
    @State private var savedItems: [SavedScenes.Item] = []
    @State private var demoItems: [SavedScenes.Item] = []
    @State private var autosavedItems: [SavedScenes.Item] = []
    @State private var mascotIntroduced = false
    @State private var poseIndex = ProPictureView.sPictureIndex
    @StateObject private var opener = SceneOpener()
    @State private var shareItem: SavedScenes.Item?
    @State private var deleteItem: SavedScenes.Item?
    #if DEBUG
    @AppStorage(AppSettings.monetizationEnabledKey) private var debugMonetizationEnabled = AppSettings.defaultMonetizationEnabled
    @AppStorage(AppSettings.limitProjectSlotsKey) private var debugLimitProjectSlots = true
    #endif

    private var limitProjectSlots: Bool {
        #if DEBUG
        let _ = (debugMonetizationEnabled, debugLimitProjectSlots)
        #endif
        return AppSettings.limitProjectSlots
    }

    init(
        onOpen: ((SavedScenes.Item) -> Void)? = nil,
        versionName: String? = nil,
        showUnlockPro: Bool = false,
        onOpenSettings: (() -> Void)? = nil,
        onUnlockPro: (() -> Void)? = nil
    ) {
        self.onOpen = onOpen
        self.versionName = versionName
        self.showUnlockPro = showUnlockPro
        self.onOpenSettings = onOpenSettings
        self.onUnlockPro = onUnlockPro
    }

    var body: some View {
        GeometryReader { proxy in
            let count = max(Int(proxy.size.width / 160), 1)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: count)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let versionName, let onOpenSettings {
                        LandingTopStrip(
                            autosavedItems: autosavedItems,
                            versionName: versionName,
                            showUnlockPro: showUnlockPro,
                            poseIndex: $poseIndex,
                            mascotIntroduced: $mascotIntroduced,
                            onOpenAutosaved: open,
                            onOpenSettings: onOpenSettings,
                            onUnlockPro: { onUnlockPro?() }
                        )
                    } else if !autosavedItems.isEmpty {
                        LandingSectionHeader("Autosaved")
                        ScrollView(.horizontal) {
                            HStack(spacing: 4) {
                                ForEach(autosavedItems) { item in
                                    Button { open(item) } label: {
                                        AutosavedSceneCell(item: item)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("autosavedScene_\(item.name)")
                                }
                            }
                            .padding(.leading, 12)
                        }
                        .scrollIndicators(.hidden)
                        .frame(height: 64)
                    }
                    if !savedItems.isEmpty {
                        ZStack(alignment: .trailing) {
                            LandingSectionHeader("Saved")
                            if limitProjectSlots {
                                let maxSlots = AppSettings.defaultMaxProjectSlots
                                let isFull = savedItems.count >= maxSlots
                                Text("\(savedItems.count) / \(maxSlots) FREE")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.66)
                                    .foregroundStyle(isFull ? Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255) : .white.opacity(0.58))
                                    .padding(.horizontal, 6)
                                    .background(LandingScreen.pane)
                                    .padding(.top, 10)
                                    .padding(.bottom, 6)
                            }
                        }
                        LazyVGrid(columns: columns, spacing: 0) {
                            ForEach(savedItems) { item in
                                sceneButton(item)
                                    .accessibilityIdentifier("savedScene_\(item.name)")
                                    .contextMenu {
                                        Button("Open") { open(item) }
                                        Button("Share") {
                                            Analytics.event("scene_shared")
                                            shareItem = item
                                        }
                                        Button("Delete", role: .destructive) { deleteItem = item }
                                    }
                            }
                        }
                    }
                    if !demoItems.isEmpty {
                        LandingSectionHeader("Demos")
                            .accessibilityIdentifier("savedScenes_demosSeparator")
                        LazyVGrid(columns: columns, spacing: 0) {
                            ForEach(demoItems) { item in
                                sceneButton(item)
                                    .accessibilityIdentifier("demoScene_\(item.name)")
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
        }
        .background(LandingScreen.pane.ignoresSafeArea())
        .sceneLoadingOverlay(name: opener.loadingName)
        .sceneEditorDestination(opener)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: .savedScenesDidChange)) { _ in
            reload()
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(url: item.url)
        }
        .alert(
            "Delete “\(deleteItem?.name ?? "")”?",
            isPresented: Binding(
                get: { deleteItem != nil },
                set: { if !$0 { deleteItem = nil } }
            )
        ) {
            Button("Delete", role: .destructive) {
                if let item = deleteItem { confirmDelete(item) }
            }
            Button("Cancel", role: .cancel) { deleteItem = nil }
        } message: {
            Text("This cartoon will be permanently deleted.")
        }
    }

    private func sceneButton(_ item: SavedScenes.Item) -> some View {
        Button { open(item) } label: {
            SavedSceneCell(item: item)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    private func open(_ item: SavedScenes.Item) {
        if let onOpen {
            onOpen(item)
            return
        }
        opener.open(item.name, source: item.kind.source, savedName: item.kind.savedName(item.name)) {
            try SceneLoader.load(url: item.url)
        }
    }

    private func reload() {
        savedItems = SavedScenes.collectSaved()
        demoItems = SavedScenes.collectDemos()
        autosavedItems = SavedScenes.collectAutosaved()
    }

    private func confirmDelete(_ item: SavedScenes.Item) {
        do {
            try FileManager.default.removeItem(at: item.url)
            savedItems.removeAll { $0.id == item.id }
            deleteItem = nil
        } catch {
            ToastCenter.show("Could not delete \(item.name): \(error.localizedDescription)")
        }
    }
}

private struct LandingTopStrip: View {
    let autosavedItems: [SavedScenes.Item]
    let versionName: String
    let showUnlockPro: Bool
    @Binding var poseIndex: Int
    @Binding var mascotIntroduced: Bool
    let onOpenAutosaved: (SavedScenes.Item) -> Void
    let onOpenSettings: () -> Void
    let onUnlockPro: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                LandingSectionHeader(
                    autosavedItems.isEmpty ? "Nothing autosaved yet" : "Autosaved",
                    topPadding: 0
                )
                if autosavedItems.isEmpty {
                    Color.clear.frame(height: 64)
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(autosavedItems) { item in
                                Button { onOpenAutosaved(item) } label: {
                                    AutosavedSceneCell(item: item)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("autosavedScene_\(item.name)")
                            }
                        }
                        .padding(.leading, 12)
                    }
                    .scrollIndicators(.hidden)
                    .frame(height: 64)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 8)

            Button(action: onOpenSettings) {
                HStack(spacing: 0) {
                    Text(versionName)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .padding(.leading, 6)
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 48, height: 48)
                }
                .padding(.horizontal, 6)
                .frame(maxHeight: .infinity)
                .background(LandingScreen.rail)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("App settings")
            .accessibilityIdentifier("landing_settings")

            if showUnlockPro {
                unlockProBlock
                    .padding(.leading, 8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var unlockProBlock: some View {
        VStack(spacing: 0) {
            Button {
                let next = (poseIndex + 1) % ProPictureView.pictureCount
                ProPictureView.sPictureIndex = next
                poseIndex = next
            } label: {
                mascotView
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("landing_pro_picture")

            Button(action: onUnlockPro) {
                unlockBannerLabel
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("landing_unlock_pro")
        }
    }

    private var mascotView: some View {
        ProPictureView(pictureIndex: poseIndex)
            .frame(width: 61, height: 36)
            .frame(width: 87, height: 52, alignment: .bottom)
            .scaleEffect(x: 1, y: mascotIntroduced ? 1 : 0, anchor: .bottom)
            .rotationEffect(.degrees(mascotIntroduced ? 0 : -8), anchor: .bottom)
            .contentShape(Rectangle())
            .onAppear {
                guard !mascotIntroduced else { return }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.58)) {
                    mascotIntroduced = true
                }
            }
    }

    private var unlockBannerLabel: some View {
        Text("Unlock PRO")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Self.proColor(poseIndex))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: 87, height: 42)
    }

    private static func proColor(_ index: Int) -> Color {
        switch index % 2 {
        case 0: return Color(red: 1, green: 225.0 / 255, blue: 90.0 / 255)
        default: return Color(red: 1, green: 122.0 / 255, blue: 114.0 / 255)
        }
    }
}

private struct ProPictureView: View {
    static let pictureCount = 2
    static var sPictureIndex = Int.random(in: 0..<pictureCount)
    private static let pictures: [CGImage] = [
        chromeImage("landing_pro_crown"),
        chromeImage("landing_pro_hat"),
    ]

    let pictureIndex: Int

    var body: some View {
        Image(decorative: Self.pictures[pictureIndex % Self.pictures.count], scale: 1)
            .resizable()
            .scaledToFit()
    }

    private static func chromeImage(_ name: String) -> CGImage {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: name, withExtension: "png"),
              let data = try? Data(contentsOf: url),
              let image = try? PNGImage.loaded(from: data, name: "chrome/\(name).png") else {
            fatalError("Landing missing required chrome/\(name).png")
        }
        return image
    }
}

private struct LandingSectionHeader: View {
    let title: String
    var topPadding: CGFloat = 10

    init(_ title: String, topPadding: CGFloat = 10) {
        self.title = title
        self.topPadding = topPadding
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .padding(.leading, 12)
                .padding(.trailing, 14)
                .padding(.vertical, 4)
                .background(LandingScreen.rail)
            LandingScreen.rail
                .frame(height: 2)
                .frame(maxWidth: .infinity)
        }
        .padding(.leading, -12)
        .padding(.top, topPadding)
        .padding(.bottom, 6)
    }
}

private struct SavedSceneCell: View {
    let item: SavedScenes.Item

    var body: some View {
        Color(red: 0x2a / 255, green: 0x2b / 255, blue: 0x36 / 255)
            .overlay {
                KFImage.dataProvider(SavedSceneThumbProvider(item: item))
                    .fade(duration: 0.2)
                    .cancelOnDisappear(true)
                    .resizable()
                    .scaledToFill()
            }
            .overlay(alignment: .bottomLeading) {
                Text(item.name)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0x16 / 255, green: 0x17 / 255, blue: 0x1f / 255).opacity(0.53))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .clipped()
            .padding(2)
    }
}

private struct AutosavedSceneCell: View {
    let item: SavedScenes.Item

    var body: some View {
        Color(red: 0x2b / 255, green: 0x2c / 255, blue: 0x38 / 255)
            .overlay {
                KFImage.dataProvider(SavedSceneThumbProvider(item: item))
                    .fade(duration: 0.1)
                    .cancelOnDisappear(true)
                    .resizable()
                    .scaledToFill()
            }
            .frame(width: 64, height: 64)
            .clipped()
    }
}
