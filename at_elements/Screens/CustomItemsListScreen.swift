import Kingfisher
import SwiftUI
import UIKit

private let slotsDarkGrey = Color(red: 0x20 / 255, green: 0x20 / 255, blue: 0x20 / 255)
private let slotsBrightGreen = Color(red: 0x99 / 255, green: 0xc9 / 255, blue: 0x3c / 255)
private let slotsThumbFill = Color(red: 0xee / 255, green: 0xee / 255, blue: 0xee / 255)
private let templateIconSize: CGFloat = 80
/// Clears the floating back circle (8 pt top pad + 44 pt button).
private let slotsGridTopPad: CGFloat = 52

struct CustomItemsListScreen: View {
    var lockedSystemNames: Set<String> = []
    @State private var items: [CustomItems.Item] = []
    @State private var templates: [Item] = []
    @State private var copyItem: CustomItems.Item?
    @State private var copyName = ""
    @State private var copyError = ""
    @State private var shareItem: CustomItems.Item?
    @State private var showingSlotsFullAlert = false
    @State private var pendingCopy: CustomItems.Item?
    @State private var showingPaywall = false
    @State private var newHintToken = 0
    @State private var newHintVisible = false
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

    var body: some View {
        HStack(spacing: 0) {
            slotsGrid
            templatesRail
        }
        .overlay {
            if items.isEmpty {
                VStack(spacing: 6) {
                    Text("Create a new item")
                        .font(.system(size: 22, weight: .semibold))
                    Text("Or use a template")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .foregroundStyle(.white)
                .contentShape(Rectangle())
                .onTapGesture(perform: pointAtNew)
                .anchorPreference(key: HintAnchorKey.self, value: .bounds) { ["hint": $0] }
            }
        }
        .overlayPreferenceValue(HintAnchorKey.self) { anchors in
            GeometryReader { geo in
                if newHintVisible, let hint = anchors["hint"], let button = anchors["new"] {
                    let text = geo[hint]
                    let target = geo[button]
                    NewItemHintLine(
                        from: CGPoint(x: text.maxX + 18, y: text.midY),
                        to: CGPoint(x: target.minX - 18, y: target.midY)
                    )
                    .id(newHintToken)
                }
            }
            .allowsHitTesting(false)
        }
        .background(slotsDarkGrey.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            FullscreenBackButton(besideMainPanel: false)
        }
        .modifier(StatusBarClearance())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .analyticsScreen("custom_items_list")
        .onAppear {
            items = CustomItems.collect()
            Task {
                // Bundled pack missing here means the boot reload skipped it; obtainBundlePack
                // already trapped in debug. Release shows an empty templates row.
                templates = await Manifest.shared.schedule { (try? AssetTemplates.list()) ?? [] }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .customItemsDidChange)) { _ in
            items = CustomItems.collect()
        }
        .sheet(item: $copyItem) { item in
            CopyCustomItemSheet(
                name: $copyName,
                error: $copyError,
                onCancel: { copyItem = nil },
                onCopy: { confirmCopy(item) }
            )
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(url: item.url)
        }
        .alert("Need More Space?", isPresented: $showingSlotsFullAlert) {
            Button("Upgrade to Pro") {
                showingPaywall = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You've reached the limit of \(AppSettings.defaultMaxCustomItems) custom items. Delete an item to make room, or upgrade to Pro to save unlimited custom items.")
        }
        .alert("Last Free Slot", isPresented: Binding(
            get: { pendingCopy != nil },
            set: { if !$0 { pendingCopy = nil } }
        )) {
            Button("Duplicate Anyway") {
                guard let item = pendingCopy else { return }
                pendingCopy = nil
                duplicateItem(item)
            }
            Button("Upgrade to Pro") {
                pendingCopy = nil
                showingPaywall = true
            }
            Button("Cancel", role: .cancel) {
                pendingCopy = nil
            }
        } message: {
            Text("This will use your last free custom-item slot. After duplicating, you must delete an item or upgrade to Pro to save a new one.")
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallSheet(source: "item_slots_limit_copy")
        }
    }

    private var slotsGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if limitProjectSlots && !items.isEmpty {
                    let maxSlots = AppSettings.defaultMaxCustomItems
                    let isFull = items.count >= maxSlots
                    HStack(spacing: 8) {
                        Text("CUSTOM ITEMS")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.66)
                            .foregroundStyle(.white.opacity(0.58))
                        Spacer(minLength: 0)
                        Text("\(items.count) / \(maxSlots) FREE")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.66)
                            .foregroundStyle(isFull ? Color(red: 0xD9 / 255, green: 0x38 / 255, blue: 0x3A / 255) : .white.opacity(0.58))
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 2),
                        GridItem(.flexible(), spacing: 2),
                    ],
                    spacing: 2
                ) {
                    ForEach(items) { item in
                        CustomItemCell(item: item, lockedSystemNames: lockedSystemNames) {
                            CustomItems.delete(item)
                            items = CustomItems.collect()
                        } onCopy: {
                            copyError = ""
                            copyName = "\(item.name)_copy"
                            copyItem = item
                        } onShare: {
                            Analytics.event("item_shared")
                            shareItem = item
                        }
                    }
                }
                .padding(2)
            }
        }
        .padding(.top, slotsGridTopPad)
        .frame(maxWidth: .infinity)
    }

    private var templatesRail: some View {
        VStack(spacing: 8) {
            NavigationLink {
                SkeletonScreen(title: "New item", unit: ItemConstructor.blank(), lockedSystemNames: lockedSystemNames)
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .bold))
                    Text("NEW")
                        .font(.system(size: 23, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(width: templateIconSize, height: templateIconSize)
                .background(slotsBrightGreen)
            }
            .buttonStyle(.plain)
            .anchorPreference(key: HintAnchorKey.self, value: .bounds) { ["new": $0] }
            .overlay {
                if newHintVisible {
                    Rectangle()
                        .stroke(.white, lineWidth: 3)
                        .id(newHintToken)
                        .modifier(HintFlash())
                        .allowsHitTesting(false)
                }
            }

            Text("Templates")
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(templates, id: \.systemName) { item in
                        NavigationLink {
                            SkeletonScreen(template: item, lockedSystemNames: lockedSystemNames)
                        } label: {
                            KFImage.dataProvider(TemplatePosterProvider(item: item))
                                .fade(duration: 0.2)
                                .cancelOnDisappear(true)
                                .resizable()
                                .scaledToFit()
                                .frame(width: templateIconSize, height: templateIconSize)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .frame(width: templateIconSize + 16)
    }

    private func pointAtNew() {
        newHintToken += 1
        newHintVisible = true
        let token = newHintToken
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if token == newHintToken {
                newHintVisible = false
            }
        }
    }

    private func confirmCopy(_ item: CustomItems.Item) {
        if AppSettings.limitProjectSlots && !CustomItems.canSave(name: copyName) {
            Analytics.event("item_slots_limit_hit", [
                "location": "copy_sheet",
                "items_count": items.count
            ])
            copyItem = nil
            showingSlotsFullAlert = true
            return
        }
        if AppSettings.limitProjectSlots, CustomItems.usesLastFreeSlot(name: copyName) {
            pendingCopy = item
            return
        }
        duplicateItem(item)
    }

    private func duplicateItem(_ item: CustomItems.Item) {
        do {
            try CustomItems.copy(item, as: copyName)
            copyItem = nil
            items = CustomItems.collect()
        } catch CustomItems.CopyError.illegalName {
            copyError = "Illegal symbols"
        } catch CustomItems.CopyError.exists {
            copyError = "Already exists"
        } catch CustomItems.CopyError.failed(let message) {
            copyError = message
        } catch {
            copyError = "Could not copy the item: \(error.localizedDescription)"
        }
    }
}

private struct HintAnchorKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct HintFlash: ViewModifier {
    @State private var bright = false

    func body(content: Content) -> some View {
        content
            .opacity(bright ? 1 : 0.15)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.16).repeatCount(7, autoreverses: true)) {
                    bright = true
                }
            }
    }
}

private struct NewItemHintLine: View {
    var from: CGPoint
    var to: CGPoint

    var body: some View {
        Path { path in
            path.move(to: from)
            path.addLine(to: to)
        }
        .stroke(slotsBrightGreen, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(HintFlash())
    }
}

private struct CustomItemCell: View {
    let item: CustomItems.Item
    let lockedSystemNames: Set<String>
    var onDelete: () -> Void
    var onCopy: () -> Void
    var onShare: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            NavigationLink {
                SkeletonScreen(item: item, lockedSystemNames: lockedSystemNames)
            } label: {
                HStack(spacing: 0) {
                    KFImage.dataProvider(CustomItemThumbProvider(item: item))
                        .fade(duration: 0.2)
                        .cancelOnDisappear(true)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipped()
                        .background(slotsThumbFill)
                        .padding(5)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.name)
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("Created \(createdDate)")
                            .font(.system(size: 12))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, 10)
                    .padding(.top, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .tint(.white)

            Menu {
                itemActions
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 60)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tint(.white)
        }
        .padding(2)
        .contentShape(Rectangle())
        .contextMenu { itemActions }
    }

    @ViewBuilder
    private var itemActions: some View {
        Button("Delete", role: .destructive, action: onDelete)
        Button("Copy", action: onCopy)
        Button("Share", action: onShare)
    }

    private var createdDate: String {
        Self.dateFormatter.string(from: Date(timeIntervalSince1970: item.mtime))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

private struct CopyCustomItemSheet: View {
    @Binding var name: String
    @Binding var error: String
    var onCancel: () -> Void
    var onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Copy")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)

            TextField("Name", text: $name)
                .font(.system(size: 22))
                .foregroundStyle(.black)
                .tint(.black)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if !error.isEmpty {
                Text(error)
                    .font(.system(size: 16))
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Cancel", action: onCancel)
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
                Spacer()
                Button("Copy", action: onCopy)
                    .font(.system(size: 17, weight: .semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0x85 / 255, green: 0xb8 / 255, blue: 0x39 / 255))
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.15))
        .presentationBackground(Color(white: 0.15))
        .presentationDetents([.medium])
    }
}
