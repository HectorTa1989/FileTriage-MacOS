import Foundation
import StoreKit
import SwiftUI
#if SWIFT_PACKAGE
import FileTriageCore
#endif

@MainActor
final class ProStore: ObservableObject {
    enum Catalog {
        case idle, loading, available(Product), unavailable
    }

    enum StoreOperation {
        case purchasing, restoring

        var title: LocalizedStringKey {
            switch self {
            case .purchasing: "Contacting the App Store…"
            case .restoring: "Restoring purchases…"
            }
        }
    }

    struct Feedback {
        let message: LocalizedStringKey
        var isError = false
    }

    @Published private(set) var entitlement: ProEntitlement = .checking
    @Published private(set) var catalog: Catalog = .idle
    @Published private(set) var operation: StoreOperation?
    @Published private(set) var feedback: Feedback?

    private let productID: String?
    private var updates: Task<Void, Never>?
    private var entitlementRefresh: Task<Void, Never>?

    var isUnlocked: Bool { entitlement == .unlocked }

    init() {
        productID = Bundle.main.object(forInfoDictionaryKey: "FileTriageProProductID") as? String
        guard productID?.isEmpty == false else {
            entitlement = .locked
            return
        }
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.process(result)
            }
        }
        Task { [weak self] in await self?.refreshEntitlement() }
    }

    deinit { updates?.cancel() }

    func loadProduct() async {
        if case .loading = catalog { return }
        guard let productID, !productID.isEmpty else {
            catalog = .unavailable
            return
        }
        catalog = .loading
        do {
            let products = try await Product.products(for: [productID])
            if let product = products.first(where: { $0.id == productID && $0.type == .nonConsumable }) {
                catalog = .available(product)
            } else {
                catalog = .unavailable
            }
        } catch {
            catalog = .unavailable
        }
    }

    func buy(using purchase: PurchaseAction) async {
        guard operation == nil, entitlement != .checking, !isUnlocked,
              case .available(let product) = catalog else { return }
        operation = .purchasing
        feedback = nil
        defer { operation = nil }
        do {
            let result = try await purchase(product)
            switch result {
            case .success(let result):
                await process(result)
                if !isUnlocked && feedback == nil {
                    feedback = Feedback(message: "Pro could not be activated. Try Restore Purchases.", isError: true)
                }
            case .pending:
                if !isUnlocked {
                    feedback = Feedback(message: "Purchase awaiting approval. Pro will unlock when Apple confirms it.")
                }
            case .userCancelled:
                break
            @unknown default:
                feedback = Feedback(message: "The App Store returned an unexpected result. Try Restore Purchases.", isError: true)
            }
        } catch StoreKitError.userCancelled {
            // Closing the App Store confirmation returns to the paywall.
        } catch {
            feedback = Feedback(message: "The purchase could not be completed. Try again or restore a previous purchase.", isError: true)
        }
    }

    func restore() async {
        guard operation == nil, entitlement != .checking else { return }
        operation = .restoring
        feedback = nil
        defer { operation = nil }
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            switch entitlement {
            case .unlocked:
                feedback = Feedback(message: "Your Pro purchase is available on this Mac.")
            case .verificationFailed:
                feedback = Feedback(message: "Your Pro purchase could not be verified. Try restoring again later.", isError: true)
            case .checking, .locked:
                feedback = Feedback(message: "No Pro purchase was found for this App Store account.")
            }
        } catch StoreKitError.userCancelled {
            // The user dismissed the App Store authentication prompt.
        } catch {
            feedback = Feedback(message: "Purchases could not be restored. Check your App Store connection and try again.", isError: true)
        }
    }

    private func process(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard let productID else { return }
        let state = Self.transactionState(result, productID: productID)
        guard state != ProTransactionState.unrelated else { return }
        // Do not wait for currentEntitlements to catch up with a just-completed
        // purchase. StoreKit can deliver the purchase result before that
        // snapshot is updated; treating the snapshot as authoritative here made
        // a successful payment briefly look locked and showed an error.
        switch state {
        case .active:
            entitlement = .unlocked
            feedback = nil
        case .revoked:
            entitlement = .locked
        case .unverified where !isUnlocked:
            feedback = Feedback(message: "Your Pro purchase could not be verified. Try Restore Purchases.", isError: true)
        default:
            break
        }
        // Deliver access before acknowledging a verified transaction. Revocations
        // are acknowledged too, while unverified transactions are never finished.
        if case .verified(let transaction) = result {
            if state == .active || state == .revoked {
                await transaction.finish()
            }
        }
        await refreshEntitlement()
    }

    private func refreshEntitlement() async {
        guard let productID, !productID.isEmpty else { return }
        // Read snapshots in order so a launch check cannot overwrite a newer purchase or revocation.
        let previous = entitlementRefresh
        let refresh = Task { [weak self] in
            await previous?.value
            var current = ProEntitlement.locked
            for await result in StoreKit.Transaction.currentEntitlements {
                current.include(Self.transactionState(result, productID: productID))
            }
            guard let self else { return }
            if (current == .unlocked) != isUnlocked { feedback = nil }
            entitlement = current
        }
        entitlementRefresh = refresh
        await refresh.value
    }

    private static func transactionState(_ result: VerificationResult<StoreKit.Transaction>, productID: String) -> ProTransactionState {
        let transaction = result.unsafePayloadValue
        let verified: Bool
        switch result {
        case .verified: verified = true
        case .unverified: verified = false
        }
        return ProTransactionState(productID: transaction.productID, expectedID: productID,
                                   isNonConsumable: transaction.productType == Product.ProductType.nonConsumable,
                                   isVerified: verified, isRevoked: transaction.revocationDate != nil)
    }
}
