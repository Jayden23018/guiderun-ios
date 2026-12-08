import XCTest
@testable import blindRun

/// 证书选填（负责人 2026-12-09）：证书页与证书文案不许再说「没证书不能接单」或指定发证机构。
/// 从 `VolunteerReadinessProgressTests` 拆出来，那个文件到了 SwiftLint 的长度上限。
final class VolunteerCertificateOptionalTests: XCTestCase {
    /// 证书选填：人脸路径的证书页任何一态都不许说接不了单。
    func testOptionalCertificateGuidanceNeverSaysTheyCannotAcceptOrders() {
        for state in [VolunteerCertificateDisplayState.notSubmitted, .pending, .approved, .rejected] {
            let line = state.guidance(isAlternativeIdentityPath: false, rejectionReason: "看不清")
            XCTAssertFalse(line.contains("无法接单"), line)
            XCTAssertFalse(line.contains("一束光"), line)
        }
    }

    /// 负责人 2026-12-09 定：证书选填，任何机构的都行。
    func testCertificateCopySaysItIsOptionalAndNamesNoIssuer() {
        XCTAssertTrue(VolunteerCertificateCopy.requirement.contains("选填"))
        XCTAssertTrue(VolunteerCertificateCopy.requirement.contains("不影响接单"))
        XCTAssertTrue(VolunteerCertificateCopy.requirement.contains("任何机构"))
        for line in [VolunteerCertificateCopy.requirement, VolunteerCertificateCopy.reviewerNote,
                     VolunteerCertificateCopy.noCertificateHelp, VolunteerCertificateCopy.rejectionFallback] {
            XCTAssertFalse(line.contains("一束光"), line)
        }
    }

    func testRejectedGuidanceOnTheCertificatePageCarriesTheReason() {
        XCTAssertEqual(
            VolunteerCertificateDisplayState.rejected.guidance(isAlternativeIdentityPath: false, rejectionReason: "证书已过期"),
            "证书未通过审核，不影响接单。未通过原因：证书已过期。修改后可以重新上传。"
        )
        XCTAssertEqual(
            VolunteerCertificateDisplayState.rejected.guidance(isAlternativeIdentityPath: false, rejectionReason: nil),
            "证书未通过审核，不影响接单。\(VolunteerCertificateCopy.rejectionFallback)"
        )
        XCTAssertEqual(
            VolunteerCertificateDisplayState.pending.guidance(isAlternativeIdentityPath: false, rejectionReason: "旧原因"),
            VolunteerCertificateDisplayState.pending.guidanceMessage,
            "不在驳回态时不许带出旧原因"
        )
    }
}
