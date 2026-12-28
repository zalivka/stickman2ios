import StoreKit
import SwiftUI
import UIKit

enum PaywallTrigger: Equatable, Identifiable {
    case landing
    case settings
    case sideMenu
    case lastProjectSlot(max: Int)
    case exportFramesLimit(sceneFrames: Int, maxFreeFrames: Int)
    case projectSlotsLimit(used: Int, max: Int, origin: String)
    case customItemSlotsLimit(used: Int, max: Int, origin: String)
    case packLimit(used: Int, max: Int, origin: String)

    var id: String {
        switch self {
        case .landing:
            return "landing"
        case .settings:
            return "settings"
        case .sideMenu:
            return "side_menu"
        case .lastProjectSlot(let max):
            return "last_project_slot_\(max)"
        case .exportFramesLimit(let sceneFrames, let maxFreeFrames):
            return "export_\(sceneFrames)_\(maxFreeFrames)"
        case .projectSlotsLimit(let used, let max, let origin):
            return "scenes_\(origin)_\(used)_\(max)"
        case .customItemSlotsLimit(let used, let max, let origin):
            return "items_\(origin)_\(used)_\(max)"
        case .packLimit(let used, let max, let origin):
            return "packs_\(origin)_\(used)_\(max)"
        }
    }

    var source: String {
        switch self {
        case .landing:
            return "landing"
        case .settings:
            return "settings"
        case .sideMenu:
            return "side_menu"
        case .lastProjectSlot:
            return "last_project_slot"
        case .exportFramesLimit:
            return "export_frames_limit"
        case .projectSlotsLimit(_, _, let origin):
            return "slots_limit_\(origin)"
        case .customItemSlotsLimit(_, _, let origin):
            return "item_slots_limit_\(origin)"
        case .packLimit(_, _, let origin):
            return origin == "settings" ? "installed_packs_settings" : "pack_limit_\(origin)"
        }
    }

    fileprivate var highlightedRow: BenefitKind? {
        switch self {
        case .exportFramesLimit:
            return .exportLength
        case .projectSlotsLimit, .lastProjectSlot:
            return .savedScenes
        case .customItemSlotsLimit:
            return .customItems
        case .packLimit:
            return .importedPacks
        case .landing, .settings, .sideMenu:
            return nil
        }
    }

    fileprivate var title: String {
        switch self {
        case .landing, .settings, .sideMenu: return "Drawing Cartoons PRO"
        case .lastProjectSlot: return "Last free cartoon slot"
        case .projectSlotsLimit: return "Save more cartoons"
        case .customItemSlotsLimit: return "Add more custom items"
        case .exportFramesLimit: return "Export your entire cartoon"
        case .packLimit: return "Import more packs"
        }
    }

    fileprivate var restrictionBanner: RestrictionBanner? {
        switch self {
        case .landing, .settings, .sideMenu:
            return nil
        case .lastProjectSlot(let max):
            return RestrictionBanner(
                isWarning: true,
                text: "1 of \(max) free slots left. Saving or overwriting still works."
            )
        case .exportFramesLimit(let sceneFrames, let maxFreeFrames):
            return RestrictionBanner(
                isWarning: false,
                text: "This cartoon has \(sceneFrames) keyframes (free limit: \(maxFreeFrames))."
            )
        case .projectSlotsLimit(let used, let max, _):
            let status = used > max
                ? "\(used) / \(max) cartoons saved (over free limit)."
                : "\(used) / \(max) cartoon slots used."
            return RestrictionBanner(
                isWarning: false,
                text: "\(status) Overwrite or delete one."
            )
        case .customItemSlotsLimit(let used, let max, let origin):
            let status = used > max
                ? "\(used) / \(max) custom items (over free limit)."
                : "\(used) / \(max) item slots used."
            let action = origin == "copy" ? "Delete one to copy." : "Overwrite or delete one."
            return RestrictionBanner(
                isWarning: false,
                text: "\(status) \(action)"
            )
        case .packLimit(let used, let max, let origin):
            let status = used > max
                ? "\(used) / \(max) packs imported (over free limit)."
                : "\(used) / \(max) pack slots used."
            let action = origin == "settings" ? "Remove a pack below." : "Remove a pack in Settings."
            return RestrictionBanner(
                isWarning: false,
                text: "\(status) \(action)"
            )
        }
    }
}

private struct RestrictionBanner {
    let isWarning: Bool
    let text: String
}

private enum BenefitKind: Hashable {
    case exportLength
    case savedScenes
    case customItems
    case importedPacks
    case outroLogo
}

private struct BenefitRowModel: Identifiable {
    let kind: BenefitKind
    let feature: String
    let free: String

    var pro: String { kind == .outroLogo ? "None" : "Unlimited" }
    var id: BenefitKind { kind }
}

/// Imports can finish while a picker is closing or a different sheet is covering
/// the caller. Resolve the presenter in the originating window, not the app root.
@MainActor
final class ImportPaywallPresenter {
    weak var window: UIWindow?

    struct Anchor: UIViewRepresentable {
        let presenter: ImportPaywallPresenter

        final class Probe: UIView {
            weak var presenter: ImportPaywallPresenter?
            override func didMoveToWindow() {
                super.didMoveToWindow()
                if let window { presenter?.window = window }
            }
        }

        func makeUIView(context: Context) -> Probe {
            let view = Probe()
            view.presenter = presenter
            return view
        }

        func updateUIView(_ view: Probe, context: Context) {}
    }

    func present(_ trigger: PaywallTrigger, fallback: String) {
        guard let window, var top = window.rootViewController else {
            ToastCenter.show(fallback)
            return
        }
        while let next = top.presentedViewController { top = next }
        if let transition = top.transitionCoordinator, top.isBeingDismissed || top.isBeingPresented {
            let queued = transition.animate(alongsideTransition: nil) { _ in
                Task { @MainActor in self.present(trigger, fallback: fallback) }
            }
            if queued { return }
        }
        guard top.viewIfLoaded?.window === window, !top.isBeingDismissed, !top.isBeingPresented,
              !(top is UIAlertController), !(top is UIDocumentPickerViewController),
              !(top is UIHostingController<PaywallSheet>) else {
            showLimit(fallback, in: window)
            return
        }
        let host = UIHostingController(rootView: PaywallSheet(trigger: trigger))
        host.modalPresentationStyle = .pageSheet
        host.preferredContentSize = CGSize(width: 900, height: 560)
        top.present(host, animated: true)
        if host.presentingViewController == nil { showLimit(fallback, in: window) }
    }

    private func showLimit(_ message: String, in window: UIWindow) {
        let label = UILabel()
        label.text = message
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .white
        label.backgroundColor = .black.withAlphaComponent(0.9)
        label.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(label)
        let safe = window.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
            label.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16)
        ])
        UIAccessibility.post(notification: .announcement, argument: message)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { label.removeFromSuperview() }
    }
}

struct PaywallSheet: View {
    let trigger: PaywallTrigger
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private enum DismissalOutcome: String {
        case dismissed
        case purchased
        case restored
        case pending
        case debugReset = "debug_reset"
    }

    @State private var outcome: DismissalOutcome = .dismissed
    @State private var toast = ""
    private let purchases = Purchases.shared

    init(trigger: PaywallTrigger) {
        self.trigger = trigger
    }

    private var busy: Bool { purchases.isPurchasing || purchases.isRestoring }

    private var benefitRows: [BenefitRowModel] {
        var rows: [BenefitRowModel] = []
        if let maxFrames = FreeLimits.maxExportKeyframes {
            rows.append(.init(kind: .exportLength, feature: "Export length", free: "\(maxFrames) keyframes"))
        }
        rows.append(.init(kind: .savedScenes, feature: "Saved cartoons", free: "\(FreeLimits.maxProjectSlots)"))
        rows.append(.init(kind: .customItems,
                          feature: FreeLimits.isEarlyAdopter ? "Create or copy items" : "Custom items\n(incl. imports)",
                          free: FreeLimits.isEarlyAdopter ? "Under \(FreeLimits.maxCustomItems) stored" : "\(FreeLimits.maxCustomItems)"))
        if let maxPacks = FreeLimits.maxInstalledPacks {
            rows.append(.init(kind: .importedPacks, feature: "Imported packs", free: "\(maxPacks)"))
        }
        rows.append(.init(kind: .outroLogo, feature: "Ending logo", free: "3 seconds"))
        return rows
    }

    var body: some View {
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            paywall
                .frame(idealWidth: 900, idealHeight: 560)
                .presentationSizing(.fitted)
        } else {
            paywall.presentationDetents([.large])
        }
    }

    private var paywall: some View {
        GeometryReader { geometry in
            let artWidth = min(geometry.size.width * 0.40, max(160, geometry.size.width - 360))
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    RiderPreview(playing: !reduceMotion && scenePhase == .active,
                                 onRiderTapped: { Analytics.event("paywall_cucumber_tapped", ["source": trigger.source]) })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)
                        .overlay(alignment: .topLeading) {
                            BackCircleButton { dismiss() }.padding(10)
                        }
                        #if DEBUG
                        .overlay(alignment: .bottomLeading) {
                            Button("Remove purchase") {
                                outcome = .debugReset
                                purchases.debugResetPurchase()
                                dismiss()
                                ToastCenter.show("Purchase reset")
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .tint(.black)
                            .disabled(busy)
                            .accessibilityIdentifier("paywall_remove_purchase")
                        }
                        #endif
                    riderFooter
                }
                .frame(width: artWidth, height: geometry.size.height)
                .background(Color(red: 1, green: 253 / 255, blue: 246 / 255).ignoresSafeArea())
                offer
                    .frame(maxWidth: 540)
                    .padding(.horizontal, geometry.size.width < 720 ? 14 : 24)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .overlay {
            if !toast.isEmpty {
                Text(toast)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 20)
                    .allowsHitTesting(false)
            }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            Analytics.event("paywall_shown", ["source": trigger.source])
            Task { await purchases.loadProduct() }
        }
        .onDisappear {
            guard outcome != .debugReset else { return }
            Analytics.event("paywall_dismissed", [
                "source": trigger.source,
                "outcome": outcome.rawValue
            ])
        }
    }

    private var offer: some View {
        ViewThatFits(in: .vertical) {
            fullOffer(compact: false)
            fullOffer(compact: true)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 10) {
                        heading(compact: true)
                        if let banner = trigger.restrictionBanner {
                            restrictionCallout(banner, compact: true)
                        }
                        comparison(compact: true)
                    }
                }
                .frame(minHeight: 120, idealHeight: 120)
                checkout
                    .padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView { fullOffer(compact: false) }
        }
        .foregroundStyle(.white)
    }

    private func fullOffer(compact: Bool) -> some View {
        VStack(spacing: 0) {
            heading(compact: compact)
                .padding(.top, compact ? 4 : 18)
            if let banner = trigger.restrictionBanner {
                restrictionCallout(banner, compact: compact)
                    .padding(.top, compact ? 6 : 10)
            }
            Spacer(minLength: compact ? 8 : 16)
            comparison(compact: compact)
            Spacer(minLength: compact ? 8 : 16)
            checkout
        }
    }

    private func heading(compact: Bool) -> some View {
        Text(trigger.title)
            .font(compact ? .title3.bold() : .title2.bold())
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
    }

    private func restrictionCallout(_ banner: RestrictionBanner, compact: Bool) -> some View {
        let fill = banner.isWarning
            ? Color(red: 0.24, green: 0.21, blue: 0.15)
            : Color(red: 0.18, green: 0.14, blue: 0.14)
        let border = banner.isWarning
            ? Color(red: 0.90, green: 0.67, blue: 0.22)
            : Color(red: 0.85, green: 0.22, blue: 0.23)
        return Text(banner.text)
            .font(compact ? .caption.weight(.medium) : .footnote.weight(.medium))
            .foregroundStyle(.white.opacity(0.92))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 6 : 8)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(border, lineWidth: 1.5)
            )
            .padding(.horizontal, 8)
            .accessibilityIdentifier("paywall_restriction_callout")
    }

    private func comparison(compact: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            comparisonGrid(compact: compact)
            ScrollView(.horizontal) {
                comparisonGrid(compact: compact)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .font(.subheadline)
    }

    private func comparisonGrid(compact: Bool) -> some View {
        Grid(horizontalSpacing: 10, verticalSpacing: compact ? 1 : 4) {
            GridRow {
                Text("Feature")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .gridColumnAlignment(.leading)
                Text("Free").foregroundStyle(.white.opacity(0.76))
                Text("PRO").foregroundStyle(SkeletonChrome.boneNew)
            }
            .font(.subheadline.bold())
            .padding(.horizontal, 8)
            .padding(.bottom, compact ? 3 : 6)
            .accessibilityHidden(true)

            ForEach(benefitRows) { row in
                GridRow {
                    Text(row.feature)
                        .fontWeight(row.kind == trigger.highlightedRow ? .bold : .regular)
                    Text(row.free).foregroundStyle(.white.opacity(0.76))
                    Text(row.pro)
                        .fontWeight(.semibold)
                        .foregroundStyle(SkeletonChrome.boneNew)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, compact ? 3 : 6)
                .background(rowHighlight(row))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.feature). Free: \(row.free). Pro: \(row.pro).")
            }
        }
    }

    private func rowHighlight(_ row: BenefitRowModel) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color(red: 0.37, green: 0.68, blue: 1).opacity(row.kind == trigger.highlightedRow ? 0.24 : 0))
    }

    private var checkout: some View {
        VStack(spacing: 0) {
            if purchases.isPro {
                Text("Drawing Cartoons PRO Unlocked")
                    .font(.headline)
                    .foregroundStyle(SkeletonChrome.boneNew)
                    .accessibilityIdentifier("paywall_unlocked")
            } else {
                Button {
                    Task { await buy() }
                } label: {
                    HStack(spacing: 8) {
                        if purchases.isPurchasing || purchases.isLoadingProduct {
                            ProgressView().tint(.black).controlSize(.small)
                        }
                        Text(buyLabel).font(.headline)
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(SkeletonChrome.boneNew, in: Capsule())
                }
                .disabled(busy || purchases.isLoadingProduct)
                .accessibilityIdentifier("paywall_buy")
                Text("One-time purchase. No subscription.")
                    .font(.footnote.weight(.medium))
                    .padding(.top, 7)
            }
        }
        .multilineTextAlignment(.center)
        .buttonStyle(.plain)
    }

    private var riderFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { footerButtons }
            VStack(spacing: 0) { footerButtons }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Color(white: 0.28))
        .multilineTextAlignment(.center)
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .layoutPriority(1)
    }

    @ViewBuilder private var footerButtons: some View {
        if !purchases.isPro {
            Button {
                Task { await restore() }
            } label: {
                Text(purchases.isRestoring ? "Restoring…" : "Restore Purchases")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(busy)
            .accessibilityIdentifier("paywall_restore")
        }
        Button {
            UIApplication.shared.open(AppSettings.privacyPolicyURL)
        } label: {
            Text("Privacy Policy")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("paywall_privacy_policy")
    }

    private var buyLabel: String {
        if let price = purchases.product?.displayPrice { return "Unlock Pro — \(price)" }
        return purchases.isLoadingProduct ? "Loading price…" : "Retry loading price"
    }

    private func buy() async {
        guard purchases.product != nil else {
            await purchases.loadProduct()
            if purchases.product == nil { showToast("Price unavailable. Check your connection and try again.") }
            return
        }
        switch await purchases.purchase(source: trigger.source) {
        case .purchased: close(with: .purchased, message: "Pro unlocked!")
        case .pending: close(with: .pending, message: "Purchase is pending approval")
        case .cancelled: break
        case .failed(let message): showToast(message)
        }
    }

    private func restore() async {
        switch await purchases.restore(source: trigger.source) {
        case .restored: close(with: .restored, message: "Pro unlocked!")
        case .notFound: showToast("No previous purchase found")
        case .cancelled: break
        case .failed(let message): showToast(message)
        }
    }

    private func close(with outcome: DismissalOutcome, message: String) {
        self.outcome = outcome
        dismiss()
        ToastCenter.show(message)
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == text { toast = "" }
        }
    }

}

private struct RiderPreview: UIViewRepresentable {
    let playing: Bool
    let onRiderTapped: () -> Void

    func makeUIView(context: Context) -> RiderView {
        let view = RiderView()
        view.onRiderTapped = onRiderTapped
        return view
    }

    func updateUIView(_ view: RiderView, context: Context) {
        view.setPlaying(playing)
        view.onRiderTapped = onRiderTapped
    }

    static func dismantleUIView(_ view: RiderView, coordinator: ()) {
        view.setPlaying(false)
    }
}
