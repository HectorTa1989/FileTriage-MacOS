public enum ProTransactionState: Equatable {
    case unrelated, unverified, revoked, active

    public init(productID: String, expectedID: String, isNonConsumable: Bool, isVerified: Bool, isRevoked: Bool) {
        guard productID == expectedID, isNonConsumable else { self = .unrelated; return }
        guard isVerified else { self = .unverified; return }
        self = isRevoked ? .revoked : .active
    }

    public func canFinish(after entitlement: ProEntitlement) -> Bool {
        self == .revoked || (self == .active && entitlement == .unlocked)
    }
}

public enum ProEntitlement: Equatable {
    case checking, locked, verificationFailed, unlocked

    public mutating func include(_ transaction: ProTransactionState) {
        switch transaction {
        case .active: self = .unlocked
        case .unverified where self != .unlocked: self = .verificationFailed
        default: break
        }
    }
}
