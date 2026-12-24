import SwiftUI

#if DEBUG
enum Analytics {
    static func boot() {}
    static func refreshSuperProperties() {}
    static func event(_: String) {}
    static func event(_: String, _: [String: Any]) {}

    @MainActor static func pushScreen(_: String) {}
    @MainActor static func popScreen(_: String) {}
}

extension View {
    func analyticsScreen(_: String) -> some View { self }
}
#else
import PostHog
import StoreKit

enum Analytics {
    private static let apiKey = "phc_kPKxH5gSyb5LSciYzVwfnVoo4BdDqHV222dtKm89GJmy"
    private static let host = "https://us.i.posthog.com"
    @MainActor private static var screenStack: [String] = []

    static func boot() {
        let config = PostHogConfig(projectToken: apiKey, host: host)
        config.captureScreenViews = false
        config.rageClickConfig.enabled = false
        PostHogSDK.shared.setup(config)
        refreshSuperProperties()
        Task {
            if let storefront = await Storefront.current {
                PostHogSDK.shared.register(["storefront": storefront.countryCode])
            }
        }
    }

    static func refreshSuperProperties() {
        PostHogSDK.shared.register([
            "monetization_enabled": AppSettings.monetizationEnabled,
            "is_pro": AppSettings.isPro,
            "first_installed_version": Records.firstInstalledVersion,
            "is_early_adopter": FreeLimits.isEarlyAdopter
        ])
    }

    static func event(_ name: String) {
        PostHogSDK.shared.capture(name)
    }

    static func event(_ name: String, _ properties: [String: Any]) {
        PostHogSDK.shared.capture(name, properties: properties)
    }

    @MainActor
    static func pushScreen(_ name: String) {
        screenStack.append(name)
        PostHogSDK.shared.screen(name)
    }

    @MainActor
    static func popScreen(_ name: String) {
        if let idx = screenStack.lastIndex(of: name) {
            let wasTop = idx == screenStack.count - 1
            screenStack.remove(at: idx)
            if wasTop, let current = screenStack.last {
                PostHogSDK.shared.screen(current)
            }
        }
    }
}

private struct AnalyticsScreenModifier: ViewModifier {
    let name: String

    func body(content: Content) -> some View {
        content
            .onAppear { Analytics.pushScreen(name) }
            .onDisappear { Analytics.popScreen(name) }
    }
}

extension View {
    func analyticsScreen(_ name: String) -> some View {
        modifier(AnalyticsScreenModifier(name: name))
    }
}
#endif
