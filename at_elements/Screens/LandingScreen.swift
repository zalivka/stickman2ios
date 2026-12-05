#if DEBUG
import BonePaper
#endif
import SwiftUI

/// Android `LandingActivity` + `MakeFragment` — MAKE/LOAD shell, no WATCH/settings/autosave.
struct LandingScreen: View {
    private enum Tab {
        case make
        case load
    }

    @State private var tab: Tab = .make

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                ZStack {
                    switch tab {
                    case .make:
                        MakePane()
                            .analyticsScreen("landing_make")
                    case .load:
                        SavedScenesGrid(showsChrome: false)
                            .analyticsScreen("landing_load")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                tabRail
            }
            .background(Self.pane.ignoresSafeArea())
            .modifier(StatusBarClearance())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var tabRail: some View {
        VStack(spacing: 0) {
            tabButton("MAKE", identifier: "landing_make", selected: tab == .make) { tab = .make }
            tabButton("LOAD", identifier: "landing_load", selected: tab == .load) { tab = .load }
        }
        .padding(5)
        .frame(width: Self.railWidth)
        .frame(maxHeight: .infinity)
        .background(Self.rail)
    }

    private func tabButton(_ title: String, identifier: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected ? Self.tabSelected : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    static let pane = Color(red: 0x3d / 255, green: 0x3e / 255, blue: 0x4c / 255)
    static let rail = Color(red: 0x24 / 255, green: 0x25 / 255, blue: 0x30 / 255)
    static let tabSelected = Color.white.opacity(0.14)
    static let railWidth: CGFloat = 100
}

/// Hiding the navigation bar drops the top safe area on iPad, so the status bar covers the first row.
/// Pad only when this view actually starts above the status bar, so a correct inset is not doubled.
struct StatusBarClearance: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { geo in
            let gap = max(0, Self.statusBarHeight - geo.frame(in: .global).minY)
            content
                .padding(.top, gap)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    private static var statusBarHeight: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.statusBarManager?.statusBarFrame.height ?? 0
    }
}

private struct MakePane: View {
    @State private var cartoonSize: CGSize = .zero
    @State private var itemsSize: CGSize = .zero
    @State private var openCartoon = false
    @State private var openItems = false
    @State private var openPaywall = false
    @StateObject private var opener = SceneOpener()
    #if DEBUG
    @AppStorage(AppSettings.monetizationEnabledKey) private var monetizationEnabled = AppSettings.defaultMonetizationEnabled
    @State private var openDesert = false
    @State private var openVillage = false
    @State private var openVillagePines = false
    @State private var openSummer = false
    @State private var openAutumn = false
    @State private var openLake = false
    @State private var openBoil = false
    @State private var openRoad = false
    @State private var openShip = false
    @State private var openDraw = false
    #else
    private let monetizationEnabled = AppSettings.defaultMonetizationEnabled
    #endif

    var body: some View {
        GeometryReader { proxy in
            let dividerX = proxy.size.width * 0.6
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    if monetizationEnabled {
                        unlockProButton
                    }
                    versionLabel
                    #if DEBUG
                    VStack(alignment: .leading, spacing: 6) {
                        Button("DEBUG: desert road") { openDesert = true }
                        Button("DEBUG: snowy village") { openVillage = true }
                        Button("DEBUG: village pines") { openVillagePines = true }
                        Button("DEBUG: summer village") { openSummer = true }
                        Button("DEBUG: autumn village") { openAutumn = true }
                        Button("DEBUG: evening lake") { openLake = true }
                        Button("DEBUG: boil demo") { openBoil = true }
                        Button("DEBUG: road loop") { openRoad = true }
                        Button("DEBUG: ship") { openShip = true }
                        Button("DEBUG: JUST DRAW") { openDraw = true }
                        Button("DEBUG: tutorial") {
                            openTutorial()
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                    #endif
                }
                .padding(.leading, 8)
                .padding(.top, 8)

                Rectangle()
                    .fill(Color(red: 0xee / 255, green: 0xee / 255, blue: 0xee / 255))
                    .frame(width: 1, height: 160)
                    .position(x: dividerX, y: proxy.size.height / 2)

                Button {
                    // The intro auto-opens once on first launch (see onAppear);
                    // New Cartoon always starts empty after that.
                    if opener.loadingName == nil {
                        Analytics.event("scene_opened", [
                            "source": "new",
                            "frames_number": 1
                        ])
                        openCartoon = true
                    }
                } label: {
                    Text("New\nCartoon")
                }
                .buttonStyle(
                    LandingHexButtonStyle(
                        idle: Self.cartoonIdle,
                        pressed: Self.cartoonPressed,
                        color: Color(red: 0x6c / 255, green: 0xae / 255, blue: 0),
                        fontSize: 16
                    )
                )
                .background(SizeReader(size: $cartoonSize))
                .position(
                    Self.center(
                        in: CGRect(x: 0, y: 0, width: dividerX, height: proxy.size.height),
                        size: cartoonSize,
                        horizontalBias: 0.764,
                        verticalBias: 0.5
                    )
                )

                Button {
                    Analytics.event("item_constructor_opened", ["source": "landing"])
                    openItems = true
                } label: {
                    Text("Items\nconstructor")
                }
                .buttonStyle(
                    LandingHexButtonStyle(
                        idle: Self.itemsIdle,
                        pressed: Self.itemsPressed,
                        color: Color(red: 0, green: 0xb6 / 255, blue: 1),
                        fontSize: 12
                    )
                )
                .background(SizeReader(size: $itemsSize))
                .position(
                    Self.center(
                        in: CGRect(x: dividerX, y: 0, width: proxy.size.width - dividerX, height: proxy.size.height),
                        size: itemsSize,
                        horizontalBias: 0.172,
                        verticalBias: 0.148
                    )
                )
            }
            .navigationDestination(isPresented: $openCartoon) {
                SceneEditorScreen(
                    scene: .empty(),
                    assets: UnitAssets(),
                    backgrounds: BackgroundAssets()
                )
            }
            .sceneEditorDestination(opener)
            .sceneLoadingOverlay(name: opener.loadingName)
            .navigationDestination(isPresented: $openItems) {
                CustomItemsListScreen()
            }
            .sheet(isPresented: $openPaywall) {
                PaywallSheet(source: "landing")
            }
            #if DEBUG
            .navigationDestination(isPresented: $openDesert) {
                BonePaperPlayerScreen(session: Self.testSession("desert_road"))
            }
            .navigationDestination(isPresented: $openVillage) {
                BonePaperPlayerScreen(session: Self.testSession("snowy_village"))
            }
            .navigationDestination(isPresented: $openVillagePines) {
                BonePaperPlayerScreen(session: Self.testSession("snowy_village_pines"))
            }
            .navigationDestination(isPresented: $openSummer) {
                BonePaperPlayerScreen(session: Self.testSession("summer_village"))
            }
            .navigationDestination(isPresented: $openAutumn) {
                BonePaperPlayerScreen(session: Self.testSession("autumn_village"))
            }
            .navigationDestination(isPresented: $openLake) {
                BonePaperPlayerScreen(session: Self.testSession("evening_lake"))
            }
            .navigationDestination(isPresented: $openBoil) {
                BoilDemoScreen()
            }
            .navigationDestination(isPresented: $openRoad) {
                RoadLoopScreen()
            }
            .navigationDestination(isPresented: $openShip) {
                ShipBoilScreen()
            }
            .navigationDestination(isPresented: $openDraw) {
                let _ = AssetsLibrarySheet.configureBonePaperImagePicker()
                BonePaperScreen(
                    sheet: BonePaperSheet(width: 640, height: 480, paper: .white)
                )
            }
            #endif
        }
        .onAppear {
            if Self.cartoonIdle == nil || Self.cartoonPressed == nil || Self.itemsIdle == nil || Self.itemsPressed == nil {
                ToastCenter.show("Landing art is missing")
            }
            maybeAutoOpenIntro()
        }
    }

    /// Android `LandingActivity.proceedApp` + `PrefUtils` first-launch: the intro
    /// opens once on the very first launch and never again. Redeemed immediately,
    /// so killing the app mid-intro does not re-trigger it. Upgraders who already
    /// finished the tutorial are marked without opening.
    private func maybeAutoOpenIntro() {
        let autoKey = SceneEditorScreen.introAutoLaunchKey
        if UserDefaults.standard.bool(forKey: autoKey) {
            return
        }
        UserDefaults.standard.set(true, forKey: autoKey)
        if UserDefaults.standard.bool(forKey: SceneEditorScreen.tutorialDoneKey) {
            return
        }
        openTutorial()
    }

    private func openTutorial() {
        opener.open("intro_scene", source: "tutorial", tutorial: true) {
            try SceneLoader.load(resource: "intro_scene", subdirectory: "demo")
        }
    }

    #if DEBUG
    private static func testSession(_ name: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "testdata") else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("LandingScreen missing testdata/\(name).json")
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("LandingScreen could not read \(url.path): \(error)")
        }
    }
    #endif

    private var unlockProButton: some View {
        Button {
            openPaywall = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(SkeletonChrome.bonesAccent)
                Text("Unlock PRO")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.14))
            )
            .overlay(
                Capsule()
                    .stroke(SkeletonChrome.bonesAccent.opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("landing_unlock_pro")
    }

    private var versionLabel: some View {
        Text("v. \(Self.versionName)")
            .font(.system(size: 13))
            .foregroundStyle(Color(white: 0x88 / 255))
            .lineLimit(1)
    }

    /// Android ConstraintLayout leftover-space bias; `position` is the view center.
    private static func center(
        in box: CGRect,
        size: CGSize,
        horizontalBias: CGFloat,
        verticalBias: CGFloat
    ) -> CGPoint {
        let margin: CGFloat = 8
        let originX = box.minX + margin + horizontalBias * (box.width - margin * 2 - size.width)
        let originY = box.minY + margin + verticalBias * (box.height - margin * 2 - size.height)
        return CGPoint(x: originX + size.width / 2, y: originY + size.height / 2)
    }

    private static let versionName: String = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !value.isEmpty
        else {
            // Info.plist: a failure here ships broken, fires on first debug run
            fatalError("LandingScreen missing CFBundleShortVersionString")
        }
        return value
    }()

    private static let cartoonIdle = chromeImage("landing_hex2")
    private static let cartoonPressed = chromeImage("landing_hex_pressed2")
    private static let itemsIdle = chromeImage("landing_hex_items")
    private static let itemsPressed = chromeImage("landing_hex_items_pressed")

    /// xxxhdpi raster — 4px per pt, matching Android density.
    private static func chromeImage(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        else {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? PNGImage.loaded(from: data, name: "chrome/\(name).png")
    }
}

/// Android `drawableTop` hex + label; `state_pressed` swaps the bitmap only.
private struct LandingHexButtonStyle: ButtonStyle {
    let idle: CGImage?
    let pressed: CGImage?
    let color: Color
    let fontSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            if let image = configuration.isPressed ? pressed : idle {
                Image(decorative: image, scale: 4)
                    .interpolation(.high)
            }
            configuration.label
                .font(.system(size: fontSize))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
        }
        .contentShape(Rectangle())
    }
}

private struct SizeReader: View {
    @Binding var size: CGSize

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .preference(key: SizePreferenceKey.self, value: proxy.size)
        }
        .onPreferenceChange(SizePreferenceKey.self) { size = $0 }
    }
}

private struct SizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}
