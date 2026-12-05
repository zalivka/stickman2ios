import Kingfisher
import SwiftUI

struct SavedScenesScreen: View {
    var body: some View {
        SavedScenesGrid(showsChrome: true)
            .analyticsScreen("saved_scenes")
    }
}

/// Android `SavedFragment` grid. Landing LOAD embeds this without the nav chrome.
struct SavedScenesGrid: View {
    var showsChrome = true
    @State private var savedItems: [SavedScenes.Item] = []
    @State private var demoItems: [SavedScenes.Item] = []
    @StateObject private var opener = SceneOpener()
    @State private var openNewCartoon = false
    @State private var showingSlotsFullAlert = false
    @State private var showingPaywall = false
    @State private var shareItem: SavedScenes.Item?
    @State private var deleteItem: SavedScenes.Item?
    private let thumbWidth: CGFloat = 160
    private let thumbHeight: CGFloat = 64
    private let gridSpacing: CGFloat = 8

    private var isSlotsFull: Bool {
        AppSettings.limitProjectSlots && savedItems.count >= AppSettings.defaultMaxProjectSlots
    }

    private var ghostSlotIndices: [Int] {
        guard AppSettings.limitProjectSlots else { return [] }
        let maxSlots = AppSettings.defaultMaxProjectSlots
        guard savedItems.count < maxSlots else { return [] }
        return Array((savedItems.count + 1)...maxSlots)
    }

    var body: some View {
        GeometryReader { proxy in
            let columns = max(Int((proxy.size.width - 16 + gridSpacing) / (thumbWidth + gridSpacing)), 1)
            let gridWidth = CGFloat(columns) * thumbWidth + CGFloat(max(columns - 1, 0)) * gridSpacing
            let sidePad = max((proxy.size.width - gridWidth) / 2, 8)
            let gridColumns = Array(repeating: GridItem(.fixed(thumbWidth), spacing: gridSpacing), count: columns)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if AppSettings.limitProjectSlots {
                        savedHeaderBar
                            .padding(.horizontal, sidePad)
                            .padding(.top, 10)
                            .padding(.bottom, 8)
                    }
                    LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                        Button {
                            if isSlotsFull {
                                Analytics.event("slots_limit_hit", [
                                    "location": "load_grid",
                                    "saved_count": savedItems.count
                                ])
                                showingSlotsFullAlert = true
                            } else if opener.loadingName == nil {
                                Analytics.event("scene_opened", [
                                    "source": "new",
                                    "frames_number": 1
                                ])
                                openNewCartoon = true
                            }
                        } label: {
                            NewCartoonSlotCell(
                                isFull: isSlotsFull,
                                maxSlots: AppSettings.defaultMaxProjectSlots,
                                width: thumbWidth,
                                height: thumbHeight
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("savedScenes_newCartoon")

                        ForEach(savedItems) { item in
                            Button {
                                opener.open(item.name, source: "saved", savedName: item.name) {
                                    try SceneLoader.load(url: item.url)
                                }
                            } label: {
                                SavedSceneCell(item: item, width: thumbWidth, height: thumbHeight)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .accessibilityIdentifier("savedScene_\(item.name)")
                            .contextMenu {
                                Button("Share") {
                                    Analytics.event("scene_shared")
                                    shareItem = item
                                }
                                Button("Delete", role: .destructive) { deleteItem = item }
                            }
                        }

                        ForEach(ghostSlotIndices, id: \.self) { slotNumber in
                            GhostSlotCell(
                                slotNumber: slotNumber,
                                maxSlots: AppSettings.defaultMaxProjectSlots,
                                showsChrome: showsChrome,
                                width: thumbWidth,
                                height: thumbHeight
                            )
                            .accessibilityIdentifier("savedScenes_ghostSlot_\(slotNumber)")
                        }
                    }
                    .padding(.top, AppSettings.limitProjectSlots ? 0 : 10)
                    .padding(.horizontal, sidePad)

                    if !demoItems.isEmpty {
                        demosSeparator
                            .padding(.horizontal, sidePad)
                            .padding(.top, 18)
                            .padding(.bottom, 10)

                        LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                            ForEach(demoItems) { item in
                                Button {
                                    opener.open(item.name, source: "demo") {
                                        try SceneLoader.load(url: item.url)
                                    }
                                } label: {
                                    SavedSceneCell(item: item, width: thumbWidth, height: thumbHeight)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("demoScene_\(item.name)")
                            }
                        }
                        .padding(.horizontal, sidePad)
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .background((showsChrome ? Color.white : LandingScreen.pane).ignoresSafeArea())
        .modifier(SavedScenesChrome(enabled: showsChrome))
        .sceneLoadingOverlay(name: opener.loadingName)
        .sceneEditorDestination(opener)
        .navigationDestination(isPresented: $openNewCartoon) {
            SceneEditorScreen(
                scene: .empty(),
                assets: UnitAssets(),
                backgrounds: BackgroundAssets()
            )
        }
        .onAppear {
            reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .savedScenesDidChange)) { _ in
            reload()
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(url: item.url)
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallSheet(source: "slots_limit_grid")
        }
        .alert("Need More Space?", isPresented: $showingSlotsFullAlert) {
            Button("Upgrade to Pro") {
                showingPaywall = true
            }
            Button("Got It", role: .cancel) {}
        } message: {
            Text("You can hold any saved cartoon to delete it and make room, or upgrade to Pro to save as many cartoons as you want.")
        }
        .alert(
            "Delete “\(deleteItem?.name ?? "")”?",
            isPresented: Binding(
                get: { deleteItem != nil },
                set: { if !$0 { deleteItem = nil } }
            )
        ) {
            Button("Delete", role: .destructive) {
                if let item = deleteItem {
                    confirmDelete(item)
                }
            }
            Button("Cancel", role: .cancel) { deleteItem = nil }
        } message: {
            Text("This cartoon will be permanently deleted.")
        }
    }

    private var savedHeaderBar: some View {
        let maxSlots = AppSettings.defaultMaxProjectSlots
        let isFull = savedItems.count >= maxSlots
        let labelColor = showsChrome ? Color.black.opacity(0.6) : Color.white.opacity(0.65)
        let badgeColor = isFull ? Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255) : labelColor
        return HStack(spacing: 8) {
            Text("SAVED PROJECTS")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(labelColor)
            Spacer()
            Text("\(savedItems.count) / \(maxSlots) FREE")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(badgeColor)
        }
    }

    private var demosSeparator: some View {
        let lineColor = showsChrome ? Color.black.opacity(0.18) : Color.white.opacity(0.22)
        let textColor = showsChrome ? Color.black.opacity(0.55) : Color.white.opacity(0.65)
        return HStack(spacing: 10) {
            Text("DEMOS")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(textColor)
            Rectangle()
                .fill(lineColor)
                .frame(height: 1)
        }
        .accessibilityIdentifier("savedScenes_demosSeparator")
    }

    private func reload() {
        savedItems = SavedScenes.collectSaved()
        demoItems = SavedScenes.collectDemos()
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

private struct SavedScenesChrome: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .navigationTitle("Saved Scenes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.white, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.light, for: .navigationBar)
        } else {
            content
        }
    }
}

private struct NewCartoonSlotCell: View {
    let isFull: Bool
    let maxSlots: Int
    let width: CGFloat
    let height: CGFloat

    private static let fullRed = Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255)

    var body: some View {
        VStack(spacing: 4) {
            if isFull {
                Text("\(maxSlots) / \(maxSlots) Slots Full")
                    .font(.system(size: 14, weight: .bold))
                Text("Get more space →")
                    .font(.system(size: 12, weight: .semibold))
                    .opacity(0.92)
                    .lineLimit(1)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("New cartoon")
                        .font(.system(size: 15, weight: .bold))
                }
            }
        }
        .foregroundStyle(isFull ? Color.white : Color.black)
        .frame(width: width, height: height)
        .background(isFull ? Self.fullRed : SkeletonChrome.boneNew)
        .clipped()
    }
}

private struct GhostSlotCell: View {
    let slotNumber: Int
    let maxSlots: Int
    let showsChrome: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let strokeColor = showsChrome ? Color.black.opacity(0.22) : Color.white.opacity(0.22)
        let fillColor = showsChrome ? Color.black.opacity(0.03) : Color.white.opacity(0.04)
        let textColor = showsChrome ? Color.black.opacity(0.4) : Color.white.opacity(0.4)
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(fillColor)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )
            VStack(spacing: 2) {
                Text("Free slot \(slotNumber) of \(maxSlots)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(textColor)
                Text("Empty")
                    .font(.system(size: 11))
                    .foregroundStyle(textColor.opacity(0.8))
            }
        }
        .frame(width: width, height: height)
    }
}

private struct SavedSceneCell: View {
    let item: SavedScenes.Item
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            KFImage.dataProvider(SavedSceneThumbProvider(item: item))
                .fade(duration: 0.2)
                .cancelOnDisappear(true)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
            Text(item.name)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 34 / 255, green: 34 / 255, blue: 34 / 255).opacity(0x55 / 255))
        }
        .frame(width: width, height: height)
        .clipped()
    }
}
