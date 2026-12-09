import SwiftUI

enum SideMenuAction: String {
    case unlockPro
    case save
    case export
    case createItems
    case editScene
    case background
    case camera
    case audio
    case speedEffects
    case assets
    case autosave
    case debug
    case settings
}

struct SideMenu: View {
    static let width: CGFloat = 200

    var onPick: (SideMenuAction) -> Void
    var exportDisabled = false

    private var showUnlockPro: Bool {
        AppSettings.monetizationEnabled && !AppSettings.isPro
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if showUnlockPro {
                    unlockRow
                    divider
                }
                row(.save, "Save project", "square.and.arrow.down")
                row(.export, "Export", "square.and.arrow.up")
                    .disabled(exportDisabled)
                    .opacity(exportDisabled ? 0.4 : 1)
                divider
                row(.createItems, "Create items", "plus.square")
                row(.editScene, "Edit scene", "slider.horizontal.3")
                row(.background, "Background", "photo")
                row(.camera, "Camera view", "camera")
                row(.speedEffects, "Speed effects", "speedometer")
                #if DEBUG
                row(.assets, "Assets", "photo.on.rectangle.angled")
                row(.autosave, "Autosave now", "clock.arrow.circlepath")
                row(.debug, "Debug", "ladybug")
                #endif
                divider
                row(.settings, "App settings", "gearshape")
            }
            .padding(.bottom, 8)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(MainPanel.pane)
        .accessibilityIdentifier("side menu")
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(white: 0.55))
            .frame(height: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }

    private var unlockRow: some View {
        Button {
            onPick(.unlockPro)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(SkeletonChrome.bonesAccent)
                    .frame(width: 22)
                Text("Unlock PRO")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu_\(SideMenuAction.unlockPro.rawValue)")
    }

    private func row(_ action: SideMenuAction, _ title: String, _ systemName: String) -> some View {
        Button {
            onPick(action)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemName)
                    .font(.system(size: 16))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 15))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(white: 0.85))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu_\(action.rawValue)")
    }
}
