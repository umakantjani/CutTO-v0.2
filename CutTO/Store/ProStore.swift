import Foundation
import StoreKit

/// CutTO Pro — one purchase, once. Table Read today; every Pro tool that
/// follows is included. Ten free asks come first, so the decision is made
/// from real outputs, not promises. Selling is not the idea.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()
    static let productID = "cutto.pro"
    static let freeAskLimit = 10

    @Published var isPro = false
    @Published var product: Product?
    @Published var purchasing = false
    @Published var lastError: String?
    @Published var asksUsed: Int

    private var updatesTask: Task<Void, Never>?
    private let asksKey = "cutto.freeAsks"

    private init() {
        asksUsed = UserDefaults.standard.integer(forKey: asksKey)
        updatesTask = Task { await self.watchTransactions() }
        Task { await self.load() }
    }

    func load() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
        } catch {
            lastError = "The store didn't answer. \(error.localizedDescription)"
        }
        await refreshEntitlement()
    }

    func refreshEntitlement() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        isPro = owned
    }

    private func watchTransactions() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result {
                if transaction.productID == Self.productID {
                    isPro = transaction.revocationDate == nil
                }
                await transaction.finish()
            }
        }
    }

    func purchase() async {
        lastError = nil
        if product == nil { await load() }
        guard let product else { return }
        purchasing = true
        defer { purchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    isPro = true
                    await transaction.finish()
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = "The purchase stumbled. \(error.localizedDescription)"
        }
    }

    func restore() async {
        lastError = nil
        try? await AppStore.sync()
        await refreshEntitlement()
        if !isPro {
            lastError = "Nothing to restore on this Apple account."
        }
    }

    var priceText: String { product?.displayPrice ?? "$4.99" }
    var asksLeft: Int { max(0, Self.freeAskLimit - asksUsed) }

    /// True = go ahead (Pro, or one free ask was just spent).
    /// False = the ten are gone; time for the honest sheet.
    func allowAsk() -> Bool {
        if isPro { return true }
        guard asksUsed < Self.freeAskLimit else { return false }
        asksUsed += 1
        UserDefaults.standard.set(asksUsed, forKey: asksKey)
        return true
    }
}
