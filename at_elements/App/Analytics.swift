import PostHog
import StoreKit

enum Analytics {
    private static let apiKey = "phc_kPKxH5gSyb5LSciYzVwfnVoo4BdDqHV222dtKm89GJmy"
    private static let host = "https://us.i.posthog.com"

    static func boot() {
        let config = PostHogConfig(projectToken: apiKey, host: host)
        config.captureScreenViews = false
        #if DEBUG
        config.flushAt = 1
        config.flushIntervalSeconds = 1
        #endif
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
            "is_pro": AppSettings.isPro
        ])
    }

    static func event(_ name: String) {
        PostHogSDK.shared.capture(name)
    }

    static func event(_ name: String, _ properties: [String: Any]) {
        PostHogSDK.shared.capture(name, properties: properties)
    }
}
