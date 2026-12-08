import SwiftUI
import UIKit

struct SkeletonSaveScreen: View {
    let lockedSystemNames: Set<String>
    var onClose: () -> Void
    var onSaveNew: (String) -> Void
    var onOverwrite: (CustomItems.Item) -> Void

    @State private var name: String
    @State private var nameError = ""
    @State private var items: [CustomItems.Item] = []
    @State private var pending: CustomItems.Item?
    @State private var saving = false
    @State private var showingSlotsFullAlert = false
    @State private var showingLastSlotAlert = false
    @State private var showingPaywall = false

    init(
        prefill: String? = nil,
        lockedSystemNames: Set<String> = [],
        onClose: @escaping () -> Void,
        onSaveNew: @escaping (String) -> Void,
        onOverwrite: @escaping (CustomItems.Item) -> Void
    ) {
        self.lockedSystemNames = lockedSystemNames
        self.onClose = onClose
        self.onSaveNew = onSaveNew
        self.onOverwrite = onOverwrite
        let trimmed = prefill?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _name = State(initialValue: trimmed.isEmpty ? ItemSaver.freeName() : trimmed)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sectionTitle("Name")
                    TextField("Name", text: $name)
                        .font(.system(size: 22))
                        .foregroundStyle(.black)
                        .tint(.black)
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.vertical, 14)
                        .padding(.horizontal, 16)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .disabled(saving)
                        .onChange(of: name) { _, _ in
                            refreshNameError()
                        }
                    if !nameError.isEmpty {
                        Text(nameError)
                            .font(.system(size: 16))
                            .foregroundStyle(.red)
                    }
                    sectionTitle("Items")
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 2),
                            GridItem(.flexible(), spacing: 2)
                        ],
                        spacing: 2
                    ) {
                        ForEach(items) { item in
                            itemCell(item)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            items = CustomItems.collect()
            refreshNameError()
        }
        .onReceive(NotificationCenter.default.publisher(for: .customItemsDidChange)) { _ in
            items = CustomItems.collect()
            refreshNameError()
        }
        .alert(overrideTitle, isPresented: overrideShown) {
            Button("Yes") {
                guard let item = pending else {
                    assertionFailure("SkeletonSaveScreen override with no item")
                    return
                }
                pending = nil
                saving = true
                onOverwrite(item)
            }
            Button("Cancel", role: .cancel) {
                pending = nil
            }
        }
        .alert("Need More Space?", isPresented: $showingSlotsFullAlert) {
            Button("Upgrade to Pro") {
                showingPaywall = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You've reached the limit of \(AppSettings.defaultMaxCustomItems) custom items. Upgrade to Pro to save more items, or tap an existing item below to override it.")
        }
        .alert("Last Free Slot", isPresented: $showingLastSlotAlert) {
            Button("Save Anyway") {
                saveNewItem()
            }
            Button("Upgrade to Pro") {
                showingPaywall = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will use your last free custom-item slot. After saving, you must delete an item or upgrade to Pro to save a new one.")
        }
        .sheet(isPresented: $showingPaywall) {
            PaywallSheet(source: "item_slots_limit_save")
        }
    }

    private var topBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton(action: onClose)
                    .disabled(saving)
                Text("Save")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: applyNew) {
                    Text("Apply")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(minWidth: 72)
                        .padding(.vertical, 8)
                        .background(SkeletonChrome.boneNew)
                        .clipShape(Capsule())
                        .opacity(canApply ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!canApply)
                .accessibilityLabel("Apply")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }

    private func itemCell(_ item: CustomItems.Item) -> some View {
        let isLocked = lockedSystemNames.contains(item.systemName)
        return Button {
            if saving || isLocked {
                return
            }
            pending = item
        } label: {
            HStack(spacing: 0) {
                SaveItemThumb(item: item)
                    .frame(width: 60, height: 60)
                    .clipped()
                    .background(Color(red: 0xee / 255, green: 0xee / 255, blue: 0xee / 255))
                    .padding(5)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(.system(size: 20))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if isLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Text(isLocked ? "Used in current scene" : "Created \(createdDate(item))")
                        .font(.system(size: 12))
                        .foregroundStyle(isLocked ? Color.orange : .white)
                        .lineLimit(1)
                }
                .padding(.leading, 10)
                .padding(.top, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(2)
        }
        .buttonStyle(.plain)
        .disabled(saving || isLocked)
        .opacity(saving || isLocked ? 0.45 : 1)
        .accessibilityLabel(isLocked ? "\(item.name), used in current scene" : item.name)
    }

    private func createdDate(_ item: CustomItems.Item) -> String {
        Self.dateFormatter.string(from: Date(timeIntervalSince1970: item.mtime))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(SkeletonChrome.toolLabel)
            .textCase(.uppercase)
    }

    private var overrideShown: Binding<Bool> {
        Binding(
            get: { pending != nil },
            set: { shown in
                if !shown {
                    pending = nil
                }
            }
        )
    }

    private var overrideTitle: String {
        let label = pending?.name ?? ""
        return "Override \(label)?"
    }

    /// Android `SaveDialog` with advanced mode off: empty is silent, illegal symbols, then an existing `.ati`.
    private func refreshNameError() {
        if name.isEmpty {
            nameError = ""
            return
        }
        if !SceneSaver.isGoodFileName(name) {
            nameError = "Illegal symbols"
            return
        }
        let stored = name.replacingOccurrences(of: " ", with: "_")
        let url = CustomItems.directory().appendingPathComponent("\(stored).\(CustomItems.ext)")
        if FileManager.default.fileExists(atPath: url.path) || nameTaken(stored) {
            nameError = "The file already exists"
            return
        }
        nameError = ""
    }

    /// The grid shows `name`, which can differ from the `.ati` filename.
    private func nameTaken(_ stored: String) -> Bool {
        let typed = name.lowercased()
        let file = stored.lowercased()
        return items.contains { item in
            item.systemName.lowercased() == file
                || item.name.lowercased() == typed
                || item.name.lowercased() == file
        }
    }

    private var canApply: Bool {
        !saving && !name.isEmpty && nameError.isEmpty
    }

    private func applyNew() {
        if !canApply {
            return
        }
        if AppSettings.limitProjectSlots && !CustomItems.canSave(name: name) {
            Analytics.event("item_slots_limit_hit", [
                "location": "save_sheet",
                "items_count": items.count
            ])
            showingSlotsFullAlert = true
            return
        }
        if AppSettings.limitProjectSlots, CustomItems.usesLastFreeSlot(name: name) {
            showingLastSlotAlert = true
            return
        }
        saveNewItem()
    }

    private func saveNewItem() {
        saving = true
        onSaveNew(name)
    }
}

private struct SaveItemThumb: View {
    let item: CustomItems.Item
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(white: 0.93)
            }
        }
        .task(id: item.cacheKey) {
            let url = item.url
            let loaded = await Task.detached(priority: .userInitiated) {
                Self.load(url)
            }.value
            image = loaded
        }
    }

    nonisolated private static func load(_ url: URL) -> UIImage? {
        do {
            let zip = try Data(contentsOf: url)
            let data = try ZipStore.dataThrowing(named: "thumb.png", in: zip)
            return UIImage(data: data)
        } catch {
            let message = ItemLoadError.text(error)
            DispatchQueue.main.async {
                ToastCenter.show(message)
            }
            return nil
        }
    }
}
