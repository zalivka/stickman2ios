import Bugsnag
import Foundation
import Observation
import StoreKit
import UIKit

@MainActor
@Observable
final class Purchases {
    static let shared = Purchases()
    static let proProductID = "zalivka.animation.pro"
    static let proUnlockedCacheKey = "pro_unlocked_cache"

    enum PurchaseOutcome: Equatable {
        case purchased
        case pending
        case cancelled
        case failed(String)
    }

    enum RestoreOutcome: Equatable {
        case restored
        case notFound
        case cancelled
        case failed(String)
    }

    private(set) var isPro: Bool
    private(set) var product: Product?
    private(set) var isLoadingProduct = false
    private(set) var isPurchasing = false
    private(set) var isRestoring = false

    @ObservationIgnored
    private var updatesTask: Task<Void, Never>?
    @ObservationIgnored
    private var reportedTransactionIDs: Set<UInt64> = []

    private init() {
        isPro = UserDefaults.standard.bool(forKey: Self.proUnlockedCacheKey)
    }

    func boot() {
        guard updatesTask == nil else { return }
        updatesTask = Task(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                await self.handleTransactionUpdate(result)
            }
        }
        Task {
            await refreshEntitlements()
            await loadProduct()
        }
    }

    func loadProduct() async {
        guard product == nil, !isLoadingProduct else { return }
        isLoadingProduct = true
        defer { isLoadingProduct = false }
        do {
            let fetched = try await Product.products(for: [Self.proProductID])
            print("[Purchases] loadProduct fetched \(fetched.count) products: \(fetched.map { "\($0.id) (\($0.displayPrice))" })")
            product = fetched.first
            if fetched.isEmpty {
                Analytics.event("product_load_failed", [
                    "product_id": Self.proProductID,
                    "reason": "empty_response"
                ])
            }
        } catch {
            print("[Purchases] loadProduct failed: \(error)")
            let nsError = error as NSError
            Analytics.event("product_load_failed", [
                "product_id": Self.proProductID,
                "reason": classifyStoreKitError(error).reason,
                "error_domain": nsError.domain,
                "error_code": nsError.code,
                "error_desc": String(describing: error)
            ])
        }
    }

    func refreshEntitlements() async {
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result,
               tx.productID == Self.proProductID,
               tx.revocationDate == nil {
                entitled = true
                break
            }
        }
        applyEntitlement(entitled)
    }

    func purchase(source: String) async -> PurchaseOutcome {
        guard !isPurchasing else { return .cancelled }
        isPurchasing = true
        defer { isPurchasing = false }

        if product == nil {
            await loadProduct()
        }
        guard let product else {
            return .failed("Product unavailable. Check your connection and try again.")
        }

        Analytics.event("purchase_started", [
            "product_id": Self.proProductID,
            "source": source
        ])

        do {
            let result = try await runPurchase(product)
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let tx):
                    let entitled = tx.productID == Self.proProductID && tx.revocationDate == nil
                    if entitled {
                        applyEntitlement(true)
                        recordPurchased(transactionID: tx.id, source: source)
                    } else {
                        await refreshEntitlements()
                    }
                    await tx.finish()
                    return entitled ? .purchased : .failed("Purchase could not be verified.")
                case .unverified(let tx, let error):
                    reportVerificationFailure(tx: tx, error: error, context: "Purchases.purchase")
                    await tx.finish()
                    let nsError = error as NSError
                    Analytics.event("purchase_failed", [
                        "product_id": Self.proProductID,
                        "source": source,
                        "reason": "unverified",
                        "error_domain": nsError.domain,
                        "error_code": nsError.code,
                        "error_desc": String(describing: error)
                    ])
                    return .failed(error.localizedDescription)
                }
            case .pending:
                Analytics.event("purchase_pending", [
                    "product_id": Self.proProductID,
                    "source": source
                ])
                return .pending
            case .userCancelled:
                Analytics.event("purchase_canceled", [
                    "product_id": Self.proProductID,
                    "source": source
                ])
                return .cancelled
            @unknown default:
                Analytics.event("purchase_failed", [
                    "product_id": Self.proProductID,
                    "source": source,
                    "reason": "unknown_result"
                ])
                return .failed("Purchase could not be completed.")
            }
        } catch StoreKitError.userCancelled {
            Analytics.event("purchase_canceled", [
                "product_id": Self.proProductID,
                "source": source
            ])
            return .cancelled
        } catch {
            let classified = classifyStoreKitError(error)
            let nsError = error as NSError
            Analytics.event("purchase_failed", [
                "product_id": Self.proProductID,
                "source": source,
                "reason": classified.reason,
                "error_domain": nsError.domain,
                "error_code": nsError.code,
                "error_desc": String(describing: error)
            ])
            if classified.reportToBugsnag {
                Bugsnag.notifyError(error) { event in
                    event.context = "Purchases.purchase"
                    event.addMetadata(Self.proProductID, key: "product_id", section: "purchases")
                    event.addMetadata(source, key: "source", section: "purchases")
                    event.addMetadata(classified.reason, key: "reason", section: "purchases")
                    return true
                }
            }
            return .failed(classified.userMessage)
        }
    }

    private func runPurchase(_ product: Product) async throws -> Product.PurchaseResult {
        if #available(iOS 18.2, *), let scene = Self.activeWindowScene() {
            return try await product.purchase(confirmIn: scene)
        }
        return try await product.purchase()
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private struct ClassifiedError {
        let reason: String
        let userMessage: String
        let reportToBugsnag: Bool
    }

    private func classifyStoreKitError(_ error: Error) -> ClassifiedError {
        if let purchaseError = error as? Product.PurchaseError {
            switch purchaseError {
            case .purchaseNotAllowed:
                return ClassifiedError(
                    reason: "purchase_not_allowed",
                    userMessage: "In-App Purchases are turned off in Screen Time / Restrictions on this device.",
                    reportToBugsnag: false
                )
            case .productUnavailable:
                return ClassifiedError(
                    reason: "product_unavailable_storekit",
                    userMessage: "Pro unlock is temporarily unavailable on the App Store. Try again later.",
                    reportToBugsnag: true
                )
            case .invalidQuantity:
                return ClassifiedError(
                    reason: "invalid_quantity",
                    userMessage: purchaseError.localizedDescription,
                    reportToBugsnag: true
                )
            case .ineligibleForOffer, .invalidOfferIdentifier, .invalidOfferPrice, .invalidOfferSignature, .missingOfferParameters:
                return ClassifiedError(
                    reason: "invalid_offer",
                    userMessage: purchaseError.localizedDescription,
                    reportToBugsnag: true
                )
            @unknown default:
                return ClassifiedError(
                    reason: "purchase_error_unknown",
                    userMessage: purchaseError.localizedDescription,
                    reportToBugsnag: true
                )
            }
        }
        if let skError = error as? StoreKitError {
            switch skError {
            case .userCancelled:
                return ClassifiedError(
                    reason: "cancelled",
                    userMessage: "Purchase cancelled.",
                    reportToBugsnag: false
                )
            case .networkError:
                return ClassifiedError(
                    reason: "network",
                    userMessage: "Could not reach the App Store. Check your connection and try again.",
                    reportToBugsnag: false
                )
            case .notAvailableInStorefront:
                return ClassifiedError(
                    reason: "not_available_in_storefront",
                    userMessage: "Pro unlock is not available in your App Store region.",
                    reportToBugsnag: false
                )
            case .notEntitled:
                return ClassifiedError(
                    reason: "not_entitled",
                    userMessage: skError.localizedDescription,
                    reportToBugsnag: true
                )
            case .systemError:
                return ClassifiedError(
                    reason: "system_error",
                    userMessage: skError.localizedDescription,
                    reportToBugsnag: true
                )
            case .unknown:
                return ClassifiedError(
                    reason: "storekit_unknown",
                    userMessage: skError.localizedDescription,
                    reportToBugsnag: true
                )
            @unknown default:
                return ClassifiedError(
                    reason: "storekit_other",
                    userMessage: skError.localizedDescription,
                    reportToBugsnag: true
                )
            }
        }
        return ClassifiedError(
            reason: "unknown_error",
            userMessage: error.localizedDescription,
            reportToBugsnag: true
        )
    }

    func restore(source: String) async -> RestoreOutcome {
        guard !isRestoring else { return isPro ? .restored : .notFound }
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch {
            print("Purchases.restore AppStore.sync failed: \(error)")
            return .failed("Could not sync with the App Store. Check your connection and try again.")
        }
        await refreshEntitlements()
        Analytics.event("purchase_restored", [
            "found": isPro,
            "source": source
        ])
        return isPro ? .restored : .notFound
    }

    #if DEBUG
    func debugResetPurchase() {
        let wasPro = isPro
        applyEntitlement(false)
        if !wasPro {
            syncDebugToggles(entitled: false)
            Analytics.refreshSuperProperties()
        }
    }
    #endif

    private func handleTransactionUpdate(_ result: VerificationResult<Transaction>) async {
        switch result {
        case .verified(let tx):
            let wasPro = isPro
            await refreshEntitlements()
            await tx.finish()
            if tx.productID == Self.proProductID,
               tx.revocationDate == nil,
               !isPurchasing,
               !wasPro,
               isPro {
                recordPurchased(transactionID: tx.id, source: "transaction_update")
            }
        case .unverified(let tx, let error):
            reportVerificationFailure(tx: tx, error: error, context: "Purchases.handleTransactionUpdate")
            await tx.finish()
        }
    }

    private func recordPurchased(transactionID: UInt64, source: String) {
        guard reportedTransactionIDs.insert(transactionID).inserted else { return }
        Analytics.event("purchased", [
            "product_id": Self.proProductID,
            "source": source
        ])
    }

    private func reportVerificationFailure(
        tx: Transaction,
        error: VerificationResult<Transaction>.VerificationError,
        context: String
    ) {
        print("\(context) unverified \(tx.productID): \(error)")
        Bugsnag.notifyError(error) { event in
            event.context = context
            event.addMetadata(tx.productID, key: "product_id", section: "purchases")
            return true
        }
    }

    private func applyEntitlement(_ entitled: Bool) {
        let changed = (isPro != entitled)
        isPro = entitled
        UserDefaults.standard.set(entitled, forKey: Self.proUnlockedCacheKey)
        #if DEBUG
        // DEBUG: `AppSettings.exportOutroLogo`/`limitProjectSlots` are standalone
        // UserDefaults toggles (Release derives them from `isPro` instead). Sync
        // them with the entitlement so debug builds behave like Release.
        if changed {
            syncDebugToggles(entitled: entitled)
        }
        #endif
        if changed {
            Analytics.refreshSuperProperties()
        }
    }

    #if DEBUG
    private func syncDebugToggles(entitled: Bool) {
        AppSettings.exportOutroLogo = !entitled
        AppSettings.limitProjectSlots = !entitled
    }
    #endif
}
