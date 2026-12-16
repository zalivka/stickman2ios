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
    @State private var poseIndex = StickmanMascotView.sPoseIndex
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

    @ViewBuilder
    private var unlockProBlock: some View {
        #if DEBUG
        VStack(spacing: 0) {
            Button {
                let next = (poseIndex + 1) % StickmanMascotView.poseCount
                StickmanMascotView.sPoseIndex = next
                poseIndex = next
            } label: {
                mascotView
            }
            .buttonStyle(.plain)

            Button(action: onUnlockPro) {
                unlockBannerLabel
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("landing_unlock_pro")
        }
        #else
        Button(action: onUnlockPro) {
            VStack(spacing: 0) {
                mascotView
                unlockBannerLabel
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("landing_unlock_pro")
        #endif
    }

    private var mascotView: some View {
        StickmanMascotView(poseIndex: poseIndex)
            .padding(2)
            .frame(width: 130)
            .frame(minHeight: 52, maxHeight: .infinity)
            .scaleEffect(x: 1, y: mascotIntroduced ? 1 : 0, anchor: .bottom)
            .rotationEffect(.degrees(mascotIntroduced ? 0 : -8), anchor: .bottom)
            .onAppear {
                guard !mascotIntroduced else { return }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.58)) {
                    mascotIntroduced = true
                }
            }
    }

    private var unlockBannerLabel: some View {
        Text("Unlock PRO")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color(red: 0x20 / 255, green: 0x20 / 255, blue: 0x20 / 255))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minWidth: 130, minHeight: 42)
            .background(Color(red: 0x45 / 255, green: 0xED / 255, blue: 0x94 / 255))
    }
}

private struct StickmanMascotView: View {
    static let poseCount = 6
    static var sPoseIndex = Int.random(in: 0..<poseCount)

    let poseIndex: Int

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 520, size.height / 208)
            let dx = (size.width - 520 * scale) * 0.5
            let dy = (size.height - 208 * scale) * 0.5
            var transform = CGAffineTransform(translationX: dx, y: dy)
                .scaledBy(x: scale, y: scale)
            let path = Self.posePath(poseIndex).applying(transform)
            context.stroke(
                path,
                with: .color(.white),
                style: StrokeStyle(lineWidth: 14 * scale, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private static func posePath(_ index: Int) -> Path {
        var p = Path()
        switch index % poseCount {
        case 0: // lounge
            p.addEllipse(in: CGRect(x: 106 - 37, y: 78 - 37, width: 74, height: 74))
            addPolyline(&p, [(75, 98), (57, 201), (150, 119)])
            addPolyline(&p, [(131, 105), (150, 119), (279, 201)])
            addPolyline(&p, [(150, 119), (231, 116), (283, 166)])
            addPolyline(&p, [(279, 201), (353, 111), (417, 201)])
            addPolyline(&p, [(279, 201), (472, 201), (485, 178)])
        case 1: // squat
            p.addEllipse(in: CGRect(x: 248 - 33, y: 45 - 33, width: 66, height: 66))
            addPolyline(&p, [(253, 78), (268, 177)])
            addPolyline(&p, [(268, 177), (166, 119), (190, 201), (146, 201)])
            addPolyline(&p, [(268, 177), (358, 119), (336, 201), (380, 201)])
            addPolyline(&p, [(256, 91), (180, 105), (210, 150), (205, 176)])
            addPolyline(&p, [(256, 91), (344, 105), (314, 150), (319, 176)])
        case 2: // meditate
            p.addEllipse(in: CGRect(x: 260 - 33, y: 43 - 33, width: 66, height: 66))
            addPolyline(&p, [(260, 76), (260, 179)])
            addPolyline(&p, [(260, 95), (209, 145), (147, 127), (138, 114)])
            addPolyline(&p, [(260, 95), (311, 145), (373, 127), (382, 114)])
            addPolyline(&p, [(260, 179), (157, 159), (183, 201), (308, 178)])
            addPolyline(&p, [(260, 179), (363, 159), (337, 201), (212, 178)])
        case 3: // handstand
            p.addEllipse(in: CGRect(x: 302 - 31, y: 163 - 31, width: 62, height: 62))
            addPolyline(&p, [(279, 142), (254, 119), (269, 59)])
            addPolyline(&p, [(254, 119), (233, 201), (211, 201)])
            addPolyline(&p, [(254, 119), (187, 104), (141, 64)])
            addPolyline(&p, [(269, 59), (187, 25), (105, 50)])
            addPolyline(&p, [(269, 59), (342, 16), (410, 53)])
        case 4: // dab
            p.addEllipse(in: CGRect(x: 216 - 28, y: 47 - 28, width: 56, height: 56))
            addPolyline(&p, [(236, 67), (248, 79), (285, 138)])
            addPolyline(&p, [(248, 79), (390, 15)])
            addPolyline(&p, [(248, 79), (162, 111), (236, 38)])
            addPolyline(&p, [(285, 138), (212, 146), (176, 201), (153, 201)])
            addPolyline(&p, [(285, 138), (386, 201), (411, 201)])
        default: // split
            p.addEllipse(in: CGRect(x: 260 - 34, y: 62 - 34, width: 68, height: 68))
            addPolyline(&p, [(260, 96), (260, 201)])
            addPolyline(&p, [(260, 115), (151, 23)])
            addPolyline(&p, [(260, 115), (369, 23)])
            addPolyline(&p, [(77, 170), (88, 201), (432, 201), (443, 170)])
        }
        return p
    }

    private static func addPolyline(_ path: inout Path, _ pts: [(CGFloat, CGFloat)]) {
        guard let first = pts.first else { return }
        path.move(to: CGPoint(x: first.0, y: first.1))
        for pt in pts.dropFirst() {
            path.addLine(to: CGPoint(x: pt.0, y: pt.1))
        }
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
