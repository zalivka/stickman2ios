import Bugsnag
import Foundation
import Observation
import StoreKit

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
        } catch {
            print("[Purchases] loadProduct failed: \(error)")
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

        Analytics.event("purchase_started", [
            "product_id": Self.proProductID,
            "source": source
        ])

        if product == nil {
            await loadProduct()
        }
        guard let product else {
            Analytics.event("purchase_failed", [
                "product_id": Self.proProductID,
                "reason": "error"
            ])
            return .failed("Product unavailable. Check your connection and try again.")
        }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let tx):
                    applyEntitlement(true)
                    await tx.finish()
                    Analytics.event("purchased", [
                        "product_id": Self.proProductID,
                        "source": source
                    ])
                    return .purchased
                case .unverified(let tx, let error):
                    reportVerificationFailure(tx: tx, error: error, context: "Purchases.purchase")
                    Analytics.event("purchase_failed", [
                        "product_id": Self.proProductID,
                        "reason": "error"
                    ])
                    return .failed(error.localizedDescription)
                }
            case .pending:
                Analytics.event("purchase_failed", [
                    "product_id": Self.proProductID,
                    "reason": "pending"
                ])
                return .pending
            case .userCancelled:
                Analytics.event("purchase_failed", [
                    "product_id": Self.proProductID,
                    "reason": "cancelled"
                ])
                return .cancelled
            @unknown default:
                Analytics.event("purchase_failed", [
                    "product_id": Self.proProductID,
                    "reason": "error"
                ])
                return .failed("Purchase could not be completed.")
            }
        } catch {
            Analytics.event("purchase_failed", [
                "product_id": Self.proProductID,
                "reason": "error"
            ])
            return .failed(error.localizedDescription)
        }
    }

    func restore() async -> RestoreOutcome {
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
        Analytics.event("purchase_restored", ["found": isPro])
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
            if tx.productID == Self.proProductID, !wasPro, isPro {
                Analytics.event("purchased", [
                    "product_id": Self.proProductID,
                    "source": "transaction_update"
                ])
            }
        case .unverified(let tx, let error):
            reportVerificationFailure(tx: tx, error: error, context: "Purchases.handleTransactionUpdate")
        }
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
