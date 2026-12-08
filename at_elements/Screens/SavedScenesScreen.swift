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
    @State private var savedItems: [SavedScenes.Item] = []
    @State private var demoItems: [SavedScenes.Item] = []
    @State private var autosavedItems: [SavedScenes.Item] = []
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

    init(onOpen: ((SavedScenes.Item) -> Void)? = nil) {
        self.onOpen = onOpen
    }

    var body: some View {
        GeometryReader { proxy in
            let count = max(Int(proxy.size.width / 160), 1)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: count)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !autosavedItems.isEmpty {
                        LandingSectionHeader("AUTOSAVED", topPadding: 8)
                        ScrollView(.horizontal) {
                            HStack(spacing: 10) {
                                ForEach(Array(autosavedItems.enumerated()), id: \.element.id) { index, item in
                                    Button { open(item) } label: {
                                        AutosavedSceneCell(item: item, isLatest: index == 0)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("autosavedScene_\(item.name)")
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .frame(height: 60)
                        .padding(.bottom, 10)
                    }
                    if !savedItems.isEmpty {
                        HStack(spacing: 8) {
                            LandingSectionHeader("SAVED")
                            Spacer(minLength: 0)
                            if limitProjectSlots {
                                let maxSlots = AppSettings.defaultMaxProjectSlots
                                let isFull = savedItems.count >= maxSlots
                                Text("\(savedItems.count) / \(maxSlots) FREE")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.66)
                                    .foregroundStyle(isFull ? Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255) : .white.opacity(0.58))
                                    .padding(.top, 12)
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
                        LandingSectionHeader("DEMOS")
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

private struct LandingSectionHeader: View {
    let title: String
    var topPadding: CGFloat = 12

    init(_ title: String, topPadding: CGFloat = 12) {
        self.title = title
        self.topPadding = topPadding
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.66)
            .foregroundStyle(.white.opacity(0.58))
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
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        }
        .padding(4)
    }
}

private struct AutosavedSceneCell: View {
    let item: SavedScenes.Item
    let isLatest: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(red: 0x2b / 255, green: 0x2c / 255, blue: 0x38 / 255)
            KFImage.dataProvider(SavedSceneThumbProvider(item: item))
                .fade(duration: 0.1)
                .cancelOnDisappear(true)
                .resizable()
                .scaledToFill()
                .frame(width: 54, height: 54)
                .clipped()
            Text(item.relativeTime)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color(red: 0xe2 / 255, green: 0xe4 / 255, blue: 0xec / 255))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .padding(.horizontal, 2)
                .background(Color(red: 0x16 / 255, green: 0x17 / 255, blue: 0x1f / 255).opacity(0.78))
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(
                    isLatest ? Color(red: 0x99 / 255, green: 0xc9 / 255, blue: 0x3c / 255).opacity(0.75) : .white.opacity(0.18),
                    lineWidth: isLatest ? 1.5 : 1
                )
        }
    }
}

private extension SavedScenes.Item {
    var relativeTime: String {
        let minutes = max(Int((Date().timeIntervalSince1970 - mtime) / 60), 0)
        if minutes < 1 { return "Just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return days == 1 ? "Yesterday" : "\(days)d ago"
    }
}
