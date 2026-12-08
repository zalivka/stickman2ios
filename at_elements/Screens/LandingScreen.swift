#if DEBUG
import BonePaper
#endif
import SwiftUI

/// Android `newlanding` LandingActivity: creation tools beside the project library.
struct LandingScreen: View {
    @State private var openCartoon = false
    @State private var openItems = false
    @State private var openPaywall = false
    @State private var openSettings = false
    @StateObject private var opener = SceneOpener()
    #if DEBUG
    @AppStorage(AppSettings.monetizationEnabledKey) private var monetizationEnabled = AppSettings.defaultMonetizationEnabled
    @AppStorage(AppSettings.exportOutroLogoKey) private var debugExportOutroLogo = true
    @AppStorage(AppSettings.limitProjectSlotsKey) private var debugLimitProjectSlots = true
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
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                Color.white.opacity(0.12).frame(height: 1)
                HStack(spacing: 0) {
                    heroColumn
                        .frame(width: Self.heroWidth)
                        .frame(maxHeight: .infinity)
                    Color.white.opacity(0.10).frame(width: 1)
                    LandingProjectsGrid(onOpen: openScene)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Self.pane.ignoresSafeArea())
            .modifier(StatusBarClearance())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $openCartoon) {
                SceneEditorScreen(scene: .empty(), assets: UnitAssets(), backgrounds: BackgroundAssets())
            }
            .sceneEditorDestination(opener)
            .sceneLoadingOverlay(name: opener.loadingName)
            .navigationDestination(isPresented: $openItems) {
                CustomItemsListScreen()
            }
            .sheet(isPresented: $openPaywall) {
                PaywallSheet(source: "landing")
            }
            .sheet(isPresented: $openSettings) {
                AppSettingsSheet()
            }
            #if DEBUG
            .overlay(alignment: .bottomTrailing) { debugBar }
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
            .navigationDestination(isPresented: $openBoil) { BoilDemoScreen() }
            .navigationDestination(isPresented: $openRoad) { RoadLoopScreen() }
            .navigationDestination(isPresented: $openShip) { ShipBoilScreen() }
            .navigationDestination(isPresented: $openDraw) {
                let _ = AssetsLibrarySheet.configureBonePaperImagePicker()
                BonePaperScreen(sheet: BonePaperSheet(width: 640, height: 480, paper: .white))
            }
            #endif
            .onAppear(perform: maybeAutoOpenIntro)
        }
        .analyticsScreen("landing")
    }

    private var isPro: Bool {
        #if DEBUG
        let _ = (debugExportOutroLogo, debugLimitProjectSlots)
        #endif
        return AppSettings.isPro
    }

    private var topBar: some View {
        let pro = isPro
        return HStack(spacing: 6) {
            Text(Self.appName)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            HStack(spacing: 3) {
                Text(Self.versionName)
                if pro {
                    Image(systemName: "crown.fill")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.45))
            .lineLimit(1)
            if monetizationEnabled && !pro {
                unlockProButton.padding(.leading, 4)
            }
            Spacer(minLength: 4)
            Button { openSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(LandingChromeButtonStyle())
            .accessibilityLabel("App settings")
            .accessibilityIdentifier("landing_settings")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Self.rail)
    }

    private var unlockProButton: some View {
        Button {
            Analytics.event("landing_unlock_pro_clicked")
            openPaywall = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(SkeletonChrome.bonesAccent)
                Text("Unlock PRO")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Color.white.opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke(Self.proBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("landing_unlock_pro")
    }

    private var heroColumn: some View {
        LinearGradient(colors: [Self.heroTop, Self.heroBottom], startPoint: .top, endPoint: .bottom)
            .overlay {
                Image(decorative: Self.background, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .opacity(0.32)
            }
            .clipped()
            .overlay {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    heroButton(
                        title: "New Cartoon",
                        idle: Self.cartoonIdle,
                        pressed: Self.cartoonPressed,
                        imageSize: 116,
                        color: Self.newCartoonLabel,
                        fontSize: 14.5,
                        identifier: "landing_new_cartoon"
                    ) {
                        guard opener.loadingName == nil else { return }
                        Analytics.event("scene_opened", ["source": "new", "frames_number": 1])
                        openCartoon = true
                    }
                    .padding(.bottom, 14)
                    Color.white.opacity(0.14)
                        .frame(width: 116, height: 1)
                    heroButton(
                        title: "Items constructor",
                        idle: Self.itemsIdle,
                        pressed: Self.itemsPressed,
                        imageSize: 74,
                        color: Self.itemsLabel,
                        fontSize: 12,
                        identifier: "landing_items_constructor"
                    ) {
                        Analytics.event("item_constructor_opened", ["source": "landing"])
                        openItems = true
                    }
                    .padding(.top, 14)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 12)
            }
    }

    private func heroButton(
        title: String,
        idle: CGImage,
        pressed: CGImage,
        imageSize: CGFloat,
        color: Color,
        fontSize: CGFloat,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title).lineLimit(1)
        }
        .buttonStyle(LandingHexButtonStyle(
            idle: idle,
            pressed: pressed,
            imageSize: imageSize,
            color: color,
            fontSize: fontSize
        ))
        .accessibilityIdentifier(identifier)
    }

    private func openScene(_ item: SavedScenes.Item) {
        opener.open(item.name, source: item.kind.source, savedName: item.kind.savedName(item.name)) {
            try SceneLoader.load(url: item.url)
        }
    }

    /// The intro opens once on first launch. Redeem immediately so an interrupted
    /// intro does not re-trigger; existing tutorial graduates are only marked.
    private func maybeAutoOpenIntro() {
        let autoKey = SceneEditorScreen.introAutoLaunchKey
        if UserDefaults.standard.bool(forKey: autoKey) { return }
        UserDefaults.standard.set(true, forKey: autoKey)
        if UserDefaults.standard.bool(forKey: SceneEditorScreen.tutorialDoneKey) { return }
        opener.open("intro_scene", source: "tutorial", tutorial: true) {
            try SceneLoader.load(resource: "intro_scene", subdirectory: "demo")
        }
    }

    #if DEBUG
    private var debugBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                Button("DEBUG: tutorial") {
                    opener.open("intro_scene", source: "tutorial", tutorial: true) {
                        try SceneLoader.load(resource: "intro_scene", subdirectory: "demo")
                    }
                }
                Button("Desert") { openDesert = true }
                Button("Village") { openVillage = true }
                Button("Pines") { openVillagePines = true }
                Button("Summer") { openSummer = true }
                Button("Autumn") { openAutumn = true }
                Button("Lake") { openLake = true }
                Button("Boil") { openBoil = true }
                Button("Road") { openRoad = true }
                Button("Ship") { openShip = true }
                Button("Draw") { openDraw = true }
                Button("Paywall") { openPaywall = true }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.orange)
            .buttonStyle(.bordered)
            .padding(8)
        }
        .frame(maxWidth: 640)
    }

    private static func testSession(_ name: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "testdata") else {
            fatalError("LandingScreen missing testdata/\(name).json")
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            fatalError("LandingScreen could not read \(url.path): \(error)")
        }
    }
    #endif

    static let pane = Color(red: 0x1b / 255, green: 0x1c / 255, blue: 0x24 / 255)
    static let rail = Color(red: 0x24 / 255, green: 0x25 / 255, blue: 0x30 / 255)
    static let heroWidth: CGFloat = 184
    private static let heroTop = Color(red: 0x4b / 255, green: 0x4e / 255, blue: 0x5e / 255)
    private static let heroBottom = Color(red: 0x3d / 255, green: 0x40 / 255, blue: 0x4f / 255)
    private static let newCartoonLabel = Color(red: 0xb5 / 255, green: 0xe5 / 255, blue: 0x50 / 255)
    private static let itemsLabel = Color(red: 0x4d / 255, green: 0xd0 / 255, blue: 1)
    private static let proBorder = Color(red: 0xfc / 255, green: 0x96 / 255, blue: 0x1f / 255).opacity(0.6)

    private static let appName: String = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
              !value.isEmpty else {
            fatalError("LandingScreen missing CFBundleDisplayName")
        }
        return value
    }()

    private static let versionName: String = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !value.isEmpty else {
            fatalError("LandingScreen missing CFBundleShortVersionString")
        }
        return value
    }()

    private static let background = chromeImage("bg_main")
    private static let cartoonIdle = chromeImage("landing_hex2")
    private static let cartoonPressed = chromeImage("landing_hex_pressed2")
    private static let itemsIdle = chromeImage("landing_hex_items")
    private static let itemsPressed = chromeImage("landing_hex_items_pressed")

    private static func chromeImage(_ name: String) -> CGImage {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: name, withExtension: "png"),
              let data = try? Data(contentsOf: url),
              let image = try? PNGImage.loaded(from: data, name: "chrome/\(name).png") else {
            fatalError("LandingScreen missing required chrome/\(name).png")
        }
        return image
    }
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

private struct LandingHexButtonStyle: ButtonStyle {
    let idle: CGImage
    let pressed: CGImage
    let imageSize: CGFloat
    let color: Color
    let fontSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            Image(decorative: configuration.isPressed ? pressed : idle, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: imageSize, height: imageSize)
            configuration.label
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.white.opacity(configuration.isPressed ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }
}

private struct LandingChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.06))
            )
            .contentShape(Rectangle())
    }
}
