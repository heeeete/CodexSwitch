import Darwin
import Foundation
import XCTest
@testable import CodexSwitch

@MainActor
final class AccountStoreTests: LocalizedTestCase {
    // 메뉴의 SwiftUI task가 취소돼도 첫 로드는 끝나며 다음 열기에서 중복 실행하지 않는다.
    func testInitialLoadOutlivesCancelledViewTask() async throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexSwitchStoreLoad-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        let accountsURL = rootURL.appendingPathComponent("accounts", isDirectory: true)
        try FileManager.default.createDirectory(at: accountsURL, withIntermediateDirectories: true)
        try Data(
            #"{"schema_version":3,"active_account_key":null,"api":{"usage":false,"account":false},"accounts":[]}"#.utf8
        ).write(to: accountsURL.appendingPathComponent("registry.json"))

        let helperURL = rootURL.appendingPathComponent("codex-auth")
        let startedURL = rootURL.appendingPathComponent("started")
        let releaseURL = rootURL.appendingPathComponent("release")
        let countURL = rootURL.appendingPathComponent("count")
        let script = """
        #!/bin/sh
        /bin/echo x >> "$CODEXSWITCH_COUNT_FILE"
        /usr/bin/touch "$CODEXSWITCH_STARTED_FILE"
        while test ! -f "$CODEXSWITCH_RELEASE_FILE"; do
            /bin/sleep 0.05
        done
        """
        try Data(script.utf8).write(to: helperURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: helperURL.path
        )

        let service = CodexAuthService(
            registryURL: accountsURL.appendingPathComponent("registry.json"),
            environment: [
                "HOME": rootURL.path,
                "CODEX_HOME": rootURL.path,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "CODEX_SWITCH_HELPER_EXECUTABLE": helperURL.path,
                "CODEXSWITCH_STARTED_FILE": startedURL.path,
                "CODEXSWITCH_RELEASE_FILE": releaseURL.path,
                "CODEXSWITCH_COUNT_FILE": countURL.path
            ]
        )
        let store = AccountStore(authService: service)
        let viewTask = Task { await store.loadLocalAccounts() }

        for _ in 0..<100 where !FileManager.default.fileExists(atPath: startedURL.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(store.isLoading)
        viewTask.cancel()
        try Data().write(to: releaseURL)
        await viewTask.value

        XCTAssertFalse(store.isLoading)
        await store.loadLocalAccounts()
        let invocationCount = try String(contentsOf: countURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .count
        XCTAssertEqual(invocationCount, 1)
    }

    // 계정 없이 시작한 Codex도 새로 고침을 누르면 그 뒤에 생긴 기존 로그인을 다시 가져온다.
    func testRefreshImportsLoginThatAppearedAfterEmptyStart() async throws {
        let suite = "StoreEmptyRefresh-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = LateLoginService()
        let store = AccountStore(authService: service, userDefaults: defaults, resetCreditLoader: { _ in [] })
        await store.loadLocalAccounts()
        XCTAssertTrue(store.accounts.isEmpty)
        store.refresh()
        for _ in 0..<200 where store.isBusy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.accounts.map(\.account.email), ["late@example.com"])
        let refreshCalls = await service.refreshCalls
        XCTAssertEqual(refreshCalls, 0)
    }

    // 그날 처음 읽은 주간 사용량은 앱을 다시 켜도 유지되어 오늘 쓴 양이 0부터 다시 세어지지 않는다.
    func testDailyBaselineSurvivesRestart() throws {
        let suite = "StoreDailyBaseline-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        defer { defaults.removePersistentDomain(forName: suite) }
        func registry(used: Int) throws -> AccountRegistry {
            let data = try JSONSerialization.data(withJSONObject: [
                "schema_version": 3, "active_account_key": "work",
                "accounts": [["account_key": "work", "email": "work@example.com",
                              "last_usage": ["primary": ["used_percent": used, "window_minutes": 10_080,
                                                         "resets_at": Int(Date().timeIntervalSince1970) + 172_800]]]]
            ])
            return try JSONDecoder().decode(AccountRegistry.self, from: data)
        }
        AccountStore(userDefaults: defaults, resetCreditLoader: { _ in [] }).applyPreviewRegistry(try registry(used: 38))
        let restarted = AccountStore(userDefaults: defaults, resetCreditLoader: { _ in [] })
        restarted.applyPreviewRegistry(try registry(used: 50))
        XCTAssertEqual(restarted.activeAccount?.dailyBaselines["10080|"]?.usedPercent, 38)
        // 서비스별로 따로 저장해 같은 식별자의 다른 서비스 계정과 섞이지 않는다.
        XCTAssertNotNil(defaults.data(forKey: "dailyUsageBaselines"))
        XCTAssertNil(defaults.data(forKey: "claudeDailyUsageBaselines"))
    }

    // 새로 고침 취소가 helper 트리를 끝내고 UI busy 상태를 반드시 해제한다.
    func testCancelRefreshClearsBusyStateAndKillsHelper() async throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexSwitchStoreCancel-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        // 계정이 없는 상태의 새로 고침은 기존 로그인이 있을 때만 helper를 실행하므로 로그인 파일을 둔다.
        try Data("{}".utf8).write(to: rootURL.appendingPathComponent("auth.json"))

        let helperURL = rootURL.appendingPathComponent("codex-auth")
        let pidURL = rootURL.appendingPathComponent("helper.pid")
        let script = """
        #!/bin/sh
        trap '' TERM
        /bin/echo "$$" > "$CODEXSWITCH_PID_FILE"
        while :; do
            /bin/sleep 1
        done
        """
        try Data(script.utf8).write(to: helperURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: helperURL.path
        )

        let service = CodexAuthService(
            registryURL: rootURL.appendingPathComponent("accounts/registry.json"),
            environment: [
                "HOME": rootURL.path,
                "CODEX_HOME": rootURL.path,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "CODEX_SWITCH_HELPER_EXECUTABLE": helperURL.path,
                "CODEXSWITCH_PID_FILE": pidURL.path
            ]
        )
        let store = AccountStore(authService: service)

        store.refresh()
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: pidURL.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(store.isRefreshing)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pidURL.path))

        store.cancelRefresh()
        for _ in 0..<150 where store.isRefreshing {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(store.isRefreshing)

        let helperPID = pid_t(
            try String(contentsOf: pidURL, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )!
        XCTAssertNotEqual(Darwin.kill(helperPID, 0), 0)
    }
}

// 첫 가져오기에는 계정이 없고, 그 뒤에 로그인이 생긴 상황을 실제 인증 파일 없이 재현한다.
private actor LateLoginService: AccountService {
    private var importCalls = 0
    private(set) var refreshCalls = 0
    func loadRegistry() -> AccountRegistry { .empty }
    func loadOrImportLocalRegistry() -> AccountRegistry {
        importCalls += 1
        guard importCalls > 1 else { return .empty }
        return AccountRegistry(schemaVersion: 3, activeAccountKey: "late", api: nil, accounts: [
            CodexAccount(accountKey: "late", email: "late@example.com", alias: nil, accountName: nil, plan: nil,
                         authMode: "chatgpt", lastUsedAt: nil, lastUsageAt: nil, lastUsage: nil)
        ])
    }
    func refreshAccounts() { refreshCalls += 1 }
    func connectAccount() -> String { "" }
    func switchAccount(accountKey: String) {}
    func removeAccount(accountKey: String, expectedActive: Bool) -> AccountRemovalResult {
        AccountRemovalResult(credentialCleanupComplete: true)
    }
}
