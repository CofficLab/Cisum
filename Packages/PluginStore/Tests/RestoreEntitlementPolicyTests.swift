import Foundation
import Testing
@testable import PluginStore

/// #124：恢复购买的成功判据必须是「真的拿到了有效权益」，而不是
/// `AppStore.sync()` 没抛错。
struct RestoreEntitlementPolicyTests {
    private func entitlement(verified: Bool, revoked: Bool) -> RestoreEntitlementPolicy.Entitlement {
        RestoreEntitlementPolicy.Entitlement(
            isVerified: verified,
            revocationDate: revoked ? Date() : nil
        )
    }

    @Test("没有任何权益时不报恢复成功")
    func emptyEntitlementsAreNotASuccess() {
        #expect(RestoreEntitlementPolicy.isRestored([]) == false)
    }

    @Test("已验证且未撤销的权益视为恢复成功")
    func verifiedActiveEntitlementIsRestored() {
        #expect(RestoreEntitlementPolicy.isRestored([entitlement(verified: true, revoked: false)]))
    }

    @Test("被撤销的权益不算恢复成功")
    func revokedEntitlementIsNotRestored() {
        #expect(RestoreEntitlementPolicy.isRestored([entitlement(verified: false, revoked: true)]) == false)
        #expect(RestoreEntitlementPolicy.isRestored([entitlement(verified: true, revoked: true)]) == false)
    }

    @Test("未通过验证的交易不算恢复成功")
    func unverifiedEntitlementIsNotRestored() {
        #expect(RestoreEntitlementPolicy.isRestored([entitlement(verified: false, revoked: false)]) == false)
    }

    @Test("多笔权益中只要有一笔有效就算恢复成功")
    func anyActiveEntitlementIsEnough() {
        let entitlements = [
            entitlement(verified: false, revoked: false),
            entitlement(verified: true, revoked: true),
            entitlement(verified: true, revoked: false),
        ]
        #expect(RestoreEntitlementPolicy.isRestored(entitlements))
    }

    @Test("全部撤销或全部未验证时仍不报成功")
    func allInactiveEntitlementsAreNotRestored() {
        let entitlements = [
            entitlement(verified: true, revoked: true),
            entitlement(verified: false, revoked: false),
        ]
        #expect(RestoreEntitlementPolicy.isRestored(entitlements) == false)
    }
}
