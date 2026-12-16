import SwiftUI
import UIKit

struct MainPanel: View {
    static let width: CGFloat = 100
    static let pane = Color(red: 0x24 / 255, green: 0x25 / 255, blue: 0x30 / 255)
    static let play = Color(red: 1, green: 0x90 / 255, blue: 0)
    static let draw = Color(red: 0, green: 0xD7 / 255, blue: 1)
    static let insert = Color(red: 0x72 / 255, green: 0xbd / 255, blue: 0)
    static let insertActive = Color(red: 0x85 / 255, green: 0xb8 / 255, blue: 0x39 / 255)
    static let editUnit = Color(red: 0, green: 0xbd / 255, blue: 0x78 / 255)
    static let editUnitActive = Color(red: 0, green: 0x9a / 255, blue: 0x62 / 255)
    static let editFrame = Color(red: 0x44 / 255, green: 0x9e / 255, blue: 0xc9 / 255)
    static let undo = Color(red: 0, green: 0x9a / 255, blue: 0xc4 / 255)
    static let tween = Color(red: 0, green: 0xc0 / 255, blue: 0xd8 / 255)
    static let reset = Color(red: 0xf3 / 255, green: 0x54 / 255, blue: 0x54 / 255)
    /// Android `audio_palette_accent`, dominant color of `select_music.png`.
    static let effects = Color(red: 0, green: 0xC6 / 255, blue: 1)
    static let cameraEffects = Color(red: 1, green: 0x2E / 255, blue: 0x93 / 255)

    var onPlay: () -> Void = {}
    var playEnabled: Bool = true
    /// Android `audio_btn_palette`: opens the sound palette column next to the rail.
    var onEffects: (() -> Void)? = nil
    var effectsActivated = false
    var onCameraEffects: (() -> Void)? = nil
    var cameraEffectsActivated = false
    var onDraw: (() -> Void)? = nil
    var onInsert: (() -> Void)? = nil
    var onAdd: (() -> Void)? = nil
    var onEditUnit: (() -> Void)? = nil
    var onEditFrame: (() -> Void)? = nil
    var onUndo: (() -> Void)? = nil
    var undoEnabled: Bool = false
    var onMenu: (() -> Void)? = nil
    var onReset: (() -> Void)? = nil
    var onTween: (() -> Void)? = nil
    var tweenEnabled: Bool = true
    var insertActivated = false
    var editUnitActivated = false
    var editFrameActivated = false
    var menuActivated = false
    /// Tutorial: every other control keeps its slot but is invisible and untappable.
    var onlyPlay = false
    /// Hole for the play spotlight. Separate from `onlyPlay`, which is on for the whole tutorial.
    var spotlightsPlay = false
    /// Tutorial keeps Play invisible until the play step. The rail stays.
    var showsPlay = true

    @State private var undoFlashToken = 0
    @State private var undoFlashing = false

    private var buttonCount: Int {
        var count = 1 // PLAY
        if onMenu != nil { count += 1 }
        if onEffects != nil { count += 1 }
        if onCameraEffects != nil { count += 1 }
        if onDraw != nil { count += 1 }
        if onInsert != nil { count += 1 }
        if onAdd != nil { count += 1 }
        if onEditUnit != nil { count += 1 }
        if onEditFrame != nil {
            count += 2 // EDIT FRAME + inline UNDO
        } else if onUndo != nil {
            count += 1
        }
        if onTween != nil { count += 1 }
        if onReset != nil { count += 1 }
        return count
    }

    var body: some View {
        GeometryReader { proxy in
            let count = max(buttonCount, 1)
            let standardCellHeight: CGFloat = 65
            let fitsStandard = proxy.size.height >= CGFloat(count) * standardCellHeight
            let forcedHeight: CGFloat? = fitsStandard ? nil : (proxy.size.height / CGFloat(count))
            VStack(spacing: 0) {
                topButtons(forcedHeight: forcedHeight)
                if fitsStandard {
                    Spacer(minLength: 0)
                }
                if onEditFrame == nil, let onUndo {
                    undoButton(action: onUndo, forcedHeight: forcedHeight)
                }
            }
            .frame(width: Self.width, height: proxy.size.height)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Self.pane, ignoresSafeAreaEdges: [])
        .paddingLeadingIsland(background: Self.pane)
    }

    @ViewBuilder
    private func topButtons(forcedHeight: CGFloat?) -> some View {
        if let onMenu {
            let iconSize: CGFloat = forcedHeight.map { min(36, max(28, $0 - 12)) } ?? 36
            Button(action: onMenu) {
                Image(decorative: Self.navIcon, scale: UIScreen.main.scale)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                    .frame(maxWidth: .infinity, maxHeight: forcedHeight)
                    .padding(.vertical, forcedHeight == nil ? 6 : 0)
                    .background(
                        menuActivated ? Color(white: 0.22) : Color.clear,
                        ignoresSafeAreaEdges: []
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Menu")
            .accessibilityIdentifier("menu_button")
            .opacity(onlyPlay ? 0 : 1)
            .allowsHitTesting(!onlyPlay)
        }
        chromeButton(
            icon: Self.playIcon,
            title: "PLAY",
            color: Self.play,
            activated: false,
            enabled: playEnabled,
            isPlay: true,
            forcedHeight: forcedHeight,
            action: onPlay
        )
        .tutorialHole(spotlightsPlay)
        if let onEffects {
            chromeButton(
                icon: effectsActivated ? Self.musicIconSel : Self.musicIcon,
                title: "EFFECTS",
                color: effectsActivated ? .white : Self.effects,
                activated: effectsActivated,
                activatedFill: Self.effects,
                forcedHeight: forcedHeight,
                action: onEffects
            )
        }
        if let onCameraEffects {
            chromeButton(
                icon: cameraEffectsActivated ? Self.cameraEffectsIconSel : Self.cameraEffectsIcon,
                title: "EFFECTS",
                color: cameraEffectsActivated ? .white : Self.cameraEffects,
                activated: cameraEffectsActivated,
                activatedFill: Self.cameraEffects,
                forcedHeight: forcedHeight,
                action: onCameraEffects
            )
        }
        if let onDraw {
            chromeButton(
                icon: Self.drawIcon,
                title: "DRAW",
                color: Self.draw,
                activated: false,
                forcedHeight: forcedHeight,
                action: onDraw
            )
        }
        if let onInsert {
            chromeButton(
                icon: insertActivated ? Self.insertIconSel : Self.insertIcon,
                title: "INSERT",
                color: insertActivated ? .white : Self.insert,
                activated: insertActivated,
                forcedHeight: forcedHeight,
                action: onInsert
            )
        }
        if let onAdd {
            chromeButton(
                icon: Self.insertIcon,
                title: "ADD",
                color: Self.insert,
                activated: false,
                forcedHeight: forcedHeight,
                action: onAdd
            )
        }
        if let onEditUnit {
            chromeButton(
                icon: editUnitActivated ? Self.propsIconSel : Self.propsIcon,
                title: "EDIT UNIT",
                color: editUnitActivated ? .white : Self.editUnit,
                activated: editUnitActivated,
                activatedFill: Self.editUnitActive,
                forcedHeight: forcedHeight,
                action: onEditUnit
            )
        }
        if let onEditFrame {
            chromeButton(
                icon: editFrameActivated ? Self.frameIconSel : Self.frameIcon,
                title: "EDIT FRAME",
                color: editFrameActivated ? .white : Self.editFrame,
                activated: editFrameActivated,
                activatedFill: Self.editFrame,
                forcedHeight: forcedHeight,
                action: onEditFrame
            )
            undoButton(action: onUndo ?? {}, forcedHeight: forcedHeight)
        }
        if let onTween {
            chromeButton(
                icon: Self.tweenIcon,
                title: "TWEEN",
                color: Self.tween,
                activated: false,
                enabled: tweenEnabled,
                forcedHeight: forcedHeight,
                action: onTween
            )
        }
        if let onReset {
            chromeButton(
                icon: Self.resetIcon,
                title: "RESET",
                color: Self.reset,
                activated: false,
                forcedHeight: forcedHeight,
                action: onReset
            )
        }
    }

    private func undoButton(action: @escaping () -> Void, forcedHeight: CGFloat?) -> some View {
        chromeButton(
            icon: Self.undoIcon,
            title: "UNDO",
            color: undoFlashing ? .black : Self.undo,
            activated: undoFlashing,
            enabled: undoEnabled,
            activatedFill: .white,
            forcedHeight: forcedHeight,
            action: { tapUndo(action) }
        )
    }

    private func tapUndo(_ action: @escaping () -> Void) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        undoFlashToken += 1
        let token = undoFlashToken
        undoFlashing = true
        action()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 140_000_000)
            if token == undoFlashToken {
                undoFlashing = false
            }
        }
    }

    private func chromeButton(
        icon: CGImage,
        title: String,
        color: Color,
        activated: Bool,
        enabled: Bool = true,
        activatedFill: Color = insertActive,
        isPlay: Bool = false,
        forcedHeight: CGFloat? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let hidden = (onlyPlay && !isPlay) || (isPlay && !showsPlay)
        let iconSize: CGFloat = forcedHeight.map { min(36, max(26, $0 - 25)) } ?? 36
        let spacing: CGFloat = forcedHeight != nil ? 3 : 4
        return Button(action: action) {
            VStack(spacing: spacing) {
                Image(decorative: icon, scale: UIScreen.main.scale)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                Text(title)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(color)
            }
            .frame(maxWidth: .infinity, maxHeight: forcedHeight)
            .padding(.vertical, forcedHeight == nil ? 5 : 0)
            .background(
                activated ? activatedFill : Color.clear,
                ignoresSafeAreaEdges: []
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || hidden)
        .opacity(hidden ? 0 : (enabled ? 1 : 0.4))
        .accessibilityIdentifier("main_\(title.lowercased().replacingOccurrences(of: " ", with: "_"))")
    }

    private static let navIcon = chromeImage("main_btn_nav")
    private static let playIcon = chromeImage("main_btn_play")
    private static let drawIcon = chromeImage("bg_btn_draw")
    private static let insertIcon = chromeImage("main_btn_insert")
    private static let insertIconSel = chromeImage("main_btn_insert_sel")
    private static let propsIcon = chromeImage("main_btn_props")
    private static let propsIconSel = chromeImage("main_btn_props_sel")
    private static let frameIcon = chromeImage("main_btn_frames")
    private static let frameIconSel = chromeImage("main_btn_frames_sel")
    private static let undoIcon = chromeImage("main_btn_undo")
    private static let musicIcon = chromeImage("select_music")
    private static let musicIconSel = chromeImage("select_music_sel")
    private static let cameraEffectsIcon = chromeImage("btn_effects")
    private static let cameraEffectsIconSel = chromeImage("btn_effects_sel")
    private static let tweenIcon = chromeImage("btn_tween")
    private static let resetIcon = chromeImage("btn_reset")

    static func chromeImage(_ name: String) -> CGImage {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("MainPanel missing chrome/\(name).png")
        }
        do {
            let data = try Data(contentsOf: url)
            return PNGImage.cgImage(from: data, name: "chrome/\(name).png")
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("MainPanel could not read \(url.path): \(error)")
        }
    }
}
