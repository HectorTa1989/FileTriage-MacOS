import XCTest
@testable import FileTriageCore

final class ProEntitlementTests: XCTestCase {
    private let proID = "example.filetriage.pro.unlock"

    func testVerifiedCurrentNonConsumableUnlocksPro() {
        var entitlement = ProEntitlement.locked
        entitlement.include(transaction())
        XCTAssertEqual(entitlement, .unlocked)
    }

    func testOnlyTheConfiguredNonConsumableCanUnlockPro() {
        let otherProduct = transaction(productID: "example.filetriage.other")
        let wrongType = transaction(nonConsumable: false)
        var entitlement = ProEntitlement.locked
        entitlement.include(otherProduct)
        entitlement.include(wrongType)
        XCTAssertEqual(otherProduct, .unrelated)
        XCTAssertEqual(wrongType, .unrelated)
        XCTAssertEqual(entitlement, .locked)
    }

    func testUnverifiedPurchaseCannotUnlockOrBeFinished() {
        let unverified = transaction(verified: false, revoked: true)
        var entitlement = ProEntitlement.locked
        entitlement.include(unverified)
        XCTAssertEqual(entitlement, .verificationFailed)
        XCTAssertFalse(unverified.canFinish(after: .unlocked))
    }

    func testVerifiedCurrentPurchaseTakesPrecedenceOverUnverifiedRecords() {
        let unverified = transaction(verified: false)
        var entitlement = ProEntitlement.locked
        entitlement.include(unverified)
        entitlement.include(transaction())
        entitlement.include(unverified)
        XCTAssertEqual(entitlement, .unlocked)
    }

    func testRevocationLeavesFreshSnapshotLockedAndCanBeFinished() {
        let revoked = transaction(revoked: true)
        var entitlement = ProEntitlement.locked
        entitlement.include(revoked)
        XCTAssertEqual(entitlement, .locked)
        XCTAssertTrue(revoked.canFinish(after: entitlement))
    }

    func testVerifiedPurchaseCanOnlyFinishAfterAccessIsDelivered() {
        let active = transaction()
        XCTAssertFalse(active.canFinish(after: .checking))
        XCTAssertFalse(active.canFinish(after: .locked))
        XCTAssertFalse(active.canFinish(after: .verificationFailed))
        XCTAssertTrue(active.canFinish(after: .unlocked))
        XCTAssertFalse(transaction(productID: "other").canFinish(after: .unlocked))
    }

    private func transaction(productID: String? = nil, nonConsumable: Bool = true,
                             verified: Bool = true, revoked: Bool = false) -> ProTransactionState {
        ProTransactionState(productID: productID ?? proID, expectedID: proID,
                            isNonConsumable: nonConsumable, isVerified: verified, isRevoked: revoked)
    }
}
