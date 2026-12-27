import XCTest
@testable import iSessions

final class AccountTests: XCTestCase {
    private func account(email: String?, organization: String?, tier: String? = "default_claude_max_5x") -> Account {
        Account(
            name: "principal",
            source: .local(),
            profile: AccountProfile(
                email: email,
                organizationName: organization,
                organizationType: nil,
                rateLimitTier: tier,
                subscriptionType: nil,
                fetchedAt: Date()
            )
        )
    }

    func testPersonalOrganizationShowsOnlyEmail() {
        let item = account(email: "ana@example.com", organization: "ana@example.com's Organization")
        XCTAssertEqual(item.planLine, "Claude · Max 5x")
        XCTAssertEqual(item.identityLine, "ana@example.com")
    }

    func testNamedOrganizationIsAppendedToEmail() {
        let item = account(email: "ana@example.com", organization: "Acme")
        XCTAssertEqual(item.identityLine, "ana@example.com · Acme")
    }

    func testOrganizationWithoutEmail() {
        let item = account(email: nil, organization: "Acme")
        XCTAssertEqual(item.identityLine, "Acme")
    }

    func testNoProfileHasNoIdentityLine() {
        let item = Account(name: "nova", source: .local())
        XCTAssertNil(item.identityLine)
        XCTAssertEqual(item.planLine, "Claude")
        XCTAssertEqual(item.subtitle, "Claude")
    }

    func testSubtitleJoinsBothLines() {
        let item = account(email: "ana@example.com", organization: "Acme")
        XCTAssertEqual(item.subtitle, "Claude · Max 5x · ana@example.com · Acme")
    }

    // MARK: Adding an account

    func testNextConfigDirSkipsUsedAndExisting() {
        XCTAssertEqual(AccountSetup.nextConfigDir(usedDirs: [], exists: { _ in false }), "~/.claude-2")
        XCTAssertEqual(
            AccountSetup.nextConfigDir(usedDirs: ["~/.claude-3"], exists: { $0 == "~/.claude-2" }),
            "~/.claude-4"
        )
        XCTAssertEqual(
            AccountSetup.nextConfigDir(usedDirs: [NSHomeDirectory() + "/.claude-2"], exists: { _ in false }),
            "~/.claude-3",
            "a mesma pasta escrita por extenso também está em uso"
        )
    }

    func testSuggestedName() {
        func name(_ email: String?, _ organization: String?) -> String? {
            AccountSetup.suggestedName(for: account(email: email, organization: organization).profile)
        }
        XCTAssertEqual(name("ana@example.com", "Acme"), "ana · Acme")
        XCTAssertEqual(name("ana@example.com", "ana@example.com's Organization"), "ana")
        XCTAssertEqual(name(nil, "Acme"), "Acme")
        XCTAssertNil(name(nil, nil))
        XCTAssertNil(AccountSetup.suggestedName(for: nil))
    }

    func testDuplicateMatchesEmailAndOrganization() {
        let existing = account(email: "Ana@example.com", organization: "Acme")
        func duplicate(_ email: String?, _ organization: String) -> Account? {
            AccountSetup.duplicate(of: account(email: email, organization: organization).profile, in: [existing])
        }
        XCTAssertEqual(duplicate("ana@example.com", "Acme")?.id, existing.id)
        XCTAssertNil(duplicate("bia@example.com", "Acme"))
        XCTAssertNil(duplicate("ana@example.com", "Outra"))
        XCTAssertNil(duplicate(nil, "Acme"))
    }
}
