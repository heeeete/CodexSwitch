import AppKit
import XCTest
@testable import CodexSwitch

@MainActor
final class StatusMenuControllerTests: LocalizedTestCase {
    // 서비스 아이콘은 설치된 앱의 메뉴바 아이콘을 18pt template으로 쓰고, 찾지 못하면 CodexSwitch 로고로 대신한다.
    func testServiceMenuBarIconComesFromInstalledAppWithLogoFallback() throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("FakeClaude-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.fake.claude"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: resources.appendingPathComponent("TrayIconTemplate.png"))

        let claude = CodexSwitchIcon.serviceMenuBarImage(.claude, appURL: app)
        XCTAssertTrue(claude.isTemplate)
        XCTAssertEqual(claude.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(claude.accessibilityDescription, "Claude")
        // 앱이 없거나 그 서비스의 아이콘 파일이 없으면 로고로 대신한다.
        XCTAssertTrue(CodexSwitchIcon.serviceMenuBarImage(.codex, appURL: nil) === CodexSwitchIcon.menuBarImage)
        XCTAssertTrue(CodexSwitchIcon.serviceMenuBarImage(.codex, appURL: app) === CodexSwitchIcon.menuBarImage)
    }

    // 메뉴를 닫아둔 상태에서도 계정 변경·새 데이터가 메뉴바와 기본 하위 메뉴에 반영된다.
    func testUsageDisplayFollowsAccountAndDataChanges() async throws {
        _ = NSApplication.shared
        let previousMenu = NSApp.mainMenu
        let suite = "StatusUsageTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        let store = AccountStore(userDefaults: defaults, resetCreditLoader: { _ in [] })
        let now = Int64(Date().timeIntervalSince1970)
        let data = try JSONSerialization.data(withJSONObject: [
            "schema_version": 3, "active_account_key": "work",
            "accounts": [
                ["account_key": "work", "email": "work@example.com", "last_usage_at": now - 10,
                 "last_usage": ["primary": ["used_percent": 19, "window_minutes": 10_080, "resets_at": now + 100_000]]],
                ["account_key": "personal", "email": "personal@example.com", "last_usage_at": now - 10_800,
                 "last_usage": ["primary": ["used_percent": 38, "window_minutes": 10_080, "resets_at": now + 100_000]]]
            ]
        ])
        var registry = try JSONDecoder().decode(AccountRegistry.self, from: data)
        store.applyPreviewRegistry(registry)
        let controller = StatusMenuController(store: store, updateStore: UpdateStore())
        defer {
            controller.stop()
            NSApp.mainMenu = previousMenu
            defaults.removePersistentDomain(forName: suite)
        }
        let button = try XCTUnwrap(controller.statusItem.button)
        XCTAssertEqual(button.title, " 주간 81%")
        XCTAssertTrue(try XCTUnwrap(button.image).isTemplate)
        XCTAssertEqual(button.image?.size, NSSize(width: 18, height: 18))
        let switching = try XCTUnwrap(controller.menu.items.first { $0.title == "계정 변경" }?.submenu)
        let firstOption = switching.items[0]
        XCTAssertEqual(firstOption.title, "work@example.com    주간 81% 남음 · 방금")
        // Store가 방금 파일을 읽었어도 과거 사용량 기록 시각을 보존한다.
        XCTAssertEqual(switching.items[1].title, "personal@example.com    주간 62% 남음 · 3시간 전")
        store.applyPreviewRegistry(AccountRegistry(schemaVersion: 3, activeAccountKey: "personal", api: nil,
                                                  accounts: registry.accounts))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(button.title, " 주간 62%")
        XCTAssertEqual(switching.items[1].state, .on)
        XCTAssertTrue(firstOption === switching.items[0])

        registry.accounts[1].lastUsage = nil
        store.applyPreviewRegistry(AccountRegistry(schemaVersion: 3, activeAccountKey: "personal", api: nil,
                                                  accounts: registry.accounts))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(button.title, " 사용량 —")
        XCTAssertTrue(switching.items[1].title.hasSuffix("사용량 정보 없음"))
        store.applyPreviewRegistry(.empty)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(button.title, "")
    }

    // 실제 NSMenu 하위 항목이 현재 계정 표시와 작업 상태를 반영하고 상위 뷰를 보존한다.
    func testNativeAccountSubmenusTrackCurrentRegistryAndBusyState() async throws {
        _ = NSApplication.shared
        let previousMenu = NSApp.mainMenu
        let suite = "NativeAccountMenuTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        let store = AccountStore(userDefaults: defaults, resetCreditLoader: { _ in [] })
        let data = try JSONSerialization.data(withJSONObject: [
            "schema_version": 3, "active_account_key": "account-0",
            "accounts": (0..<10).map { ["account_key": "account-\($0)", "email": "account\($0)@example.com"] }
        ])
        let registry = try JSONDecoder().decode(AccountRegistry.self, from: data)
        store.applyPreviewRegistry(registry)
        let controller = StatusMenuController(store: store, updateStore: UpdateStore())
        defer {
            controller.stop()
            NSApp.mainMenu = previousMenu
            defaults.removePersistentDomain(forName: suite)
        }
        controller.menuWillOpen(controller.menu)
        let switching = try XCTUnwrap(controller.menu.items.first { $0.title == "계정 변경" }?.submenu)
        let removing = try XCTUnwrap(controller.menu.items.first { $0.title == "계정 제거" }?.submenu)
        XCTAssertEqual(switching.numberOfItems, 10)
        XCTAssertEqual(removing.numberOfItems, 10)
        XCTAssertTrue(switching.items.allSatisfy { $0.view == nil && $0.target === controller })
        XCTAssertEqual(switching.items[0].state, .on)
        XCTAssertFalse(switching.items[0].isEnabled)
        XCTAssertTrue(switching.items[1].isEnabled)
        XCTAssertTrue(removing.items[0].isEnabled)
        let firstOption = switching.items[0]
        controller.menuWillOpen(switching)
        controller.menuDidClose(switching)
        XCTAssertNotNil(controller.menu.items.first?.view)

        XCTAssertTrue(store.prepareForUpdateRestart())
        // 실제 관찰 경로로 상태가 바뀌는지 확인한다. 직접 갱신 메서드는 호출하지 않는다.
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(switching.items.allSatisfy { !$0.isEnabled })
        XCTAssertTrue(removing.items.allSatisfy { !$0.isEnabled })
        store.cancelUpdateRestart()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(switching.items[1].isEnabled)
        XCTAssertTrue(firstOption === switching.items[0])

        // 활성 계정이 없는 단일 계정도 최초 전환 대상으로 사용할 수 있다.
        store.applyPreviewRegistry(AccountRegistry(schemaVersion: 3, activeAccountKey: nil, api: nil,
                                                  accounts: [registry.accounts[0]]))
        controller.menuWillOpen(switching)
        XCTAssertEqual(switching.numberOfItems, 1)
        XCTAssertEqual(switching.items[0].state, .off)
        XCTAssertTrue(switching.items[0].isEnabled)
        store.applyPreviewRegistry(.empty)
        controller.menuWillOpen(controller.menu)
        XCTAssertTrue(switching.items.isEmpty)
        XCTAssertFalse(controller.menu.items.first { $0.title == "계정 변경" }!.isEnabled)
        // 사라진 계정의 과거 항목을 호출해도 실제 계정 작업을 시작하지 않는다.
        NSApp.sendAction(try XCTUnwrap(firstOption.action), to: controller, from: firstOption)
        XCTAssertFalse(store.isBusy)
    }

    // 1분마다 도는 새로 고침 중에는 종료할 수 있어야 하므로 종료 항목을 끄지 않는다.
    func testQuitStaysAvailableWhileRefreshing() async throws {
        _ = NSApplication.shared
        let previousMenu = NSApp.mainMenu
        let suite = "StatusQuitTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        let service = GatedRefreshService()
        let store = AccountStore(authService: service, userDefaults: defaults, resetCreditLoader: { _ in [] })
        // 계정이 있어야 일반 새로 고침 경로를 탄다.
        store.applyPreviewRegistry(AccountRegistry(schemaVersion: 3, activeAccountKey: "work", api: nil, accounts: [
            CodexAccount(accountKey: "work", email: "work@example.com", alias: nil, accountName: nil, plan: nil,
                         authMode: "chatgpt", lastUsedAt: nil, lastUsageAt: nil, lastUsage: nil)
        ]))
        let controller = StatusMenuController(store: store, updateStore: UpdateStore())
        defer {
            controller.stop()
            NSApp.mainMenu = previousMenu
            defaults.removePersistentDomain(forName: suite)
        }
        let quitItem = try XCTUnwrap(controller.menu.items.first { $0.keyEquivalent == "q" })
        // 조회는 풀어 줄 때까지 끝나지 않으므로, 관찰 경로가 반영된 뒤의 상태를 시간에 쫓기지 않고 확인한다.
        store.refresh()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(store.isRefreshing)
        XCTAssertFalse(store.isAccountOperationBusy)
        XCTAssertTrue(quitItem.isEnabled)
        XCTAssertNil(quitItem.toolTip)
        await service.release()
        for _ in 0..<200 where store.isBusy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(store.isBusy)
    }

    // 작업 중 열었던 메뉴에서도 작업 종료 후 단축키가 살아 있고 설정 창은 재사용한다.
    func testCommandsUseCurrentStateAndReuseSettingsWindow() async throws {
        _ = NSApplication.shared
        let previousMenu = NSApp.mainMenu
        let suite = "StatusMenuTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "autoRefreshEnabled")
        let store = AccountStore(userDefaults: defaults, resetCreditLoader: { _ in [] })
        store.applyPreviewRegistry(.empty)
        let updates = UpdateStore()
        let controller = StatusMenuController(store: store, updateStore: updates)
        defer {
            controller.stop()
            NSApp.mainMenu = previousMenu
            defaults.removePersistentDomain(forName: suite)
        }
        XCTAssertTrue(store.prepareForUpdateRestart())
        controller.menuWillOpen(controller.menu)
        let settingsIndex = try XCTUnwrap(controller.menu.items.firstIndex { $0.keyEquivalent == "," })
        let quitItem = try XCTUnwrap(controller.menu.items.first { $0.keyEquivalent == "q" })
        XCTAssertTrue(controller.menu.item(at: settingsIndex)!.isEnabled)
        // 인증을 바꾸는 작업이나 재시작 대기 중에는 종료 항목을 끄고 이유를 설명으로 알린다.
        XCTAssertFalse(quitItem.isEnabled)
        XCTAssertEqual(quitItem.toolTip, "진행 중인 계정 작업이 끝나면 종료할 수 있어요.")
        controller.menu.performActionForItem(at: settingsIndex)
        XCTAssertNil(controller.settingsWindow)

        store.cancelUpdateRestart()
        // 작업이 끝나면 열려 있던 메뉴에서도 관찰 경로로 종료 항목이 다시 켜진다.
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(quitItem.isEnabled)
        XCTAssertNil(quitItem.toolTip)
        controller.menu.performActionForItem(at: settingsIndex)
        let firstWindow = try XCTUnwrap(controller.settingsWindow)
        firstWindow.close()
        // 상태바 메뉴와 앱 메뉴가 같은 설정 창 생성 경로를 사용한다.
        let applicationMenu = try XCTUnwrap(NSApp.mainMenu?.items.first?.submenu)
        let appSettingsIndex = try XCTUnwrap(applicationMenu.items.firstIndex { $0.keyEquivalent == "," })
        applicationMenu.performActionForItem(at: appSettingsIndex)
        XCTAssertTrue(firstWindow === controller.settingsWindow)
        XCTAssertTrue(firstWindow.isVisible)
        // 설정 창을 ⌘W로 닫을 수 있도록 키 윈도우가 받는 닫기 명령을 앱 메뉴에 둔다.
        let closeCommand = try XCTUnwrap(applicationMenu.items.first { $0.keyEquivalent == "w" })
        XCTAssertEqual(closeCommand.action, #selector(NSWindow.performClose(_:)))
        XCTAssertNil(closeCommand.target)
        // 열린 설정에서 업데이트 안내가 추가돼도 창 내부에 모두 들어가야 한다.
        UpdateUserDriver(store: updates).showReady { _ in }
        try await Task.sleep(for: .milliseconds(50))
        firstWindow.contentView?.layoutSubtreeIfNeeded()
        let requiredHeight = try XCTUnwrap(firstWindow.contentView?.fittingSize.height)
        XCTAssertGreaterThanOrEqual(firstWindow.contentLayoutRect.height, requiredHeight)
        controller.menuDidClose(controller.menu)
        XCTAssertNil(controller.menu.items.first?.view)
    }
}

// 풀어 줄 때까지 새로 고침을 끝내지 않는 대역이며 실제 인증 파일이나 앱을 건드리지 않는다.
private actor GatedRefreshService: AccountService {
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?
    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
    func loadRegistry() -> AccountRegistry { .empty }
    func loadOrImportLocalRegistry() -> AccountRegistry { .empty }
    func refreshAccounts() async {
        if !released { await withCheckedContinuation { waiter = $0 } }
    }
    func connectAccount() -> String { "" }
    func switchAccount(accountKey: String) {}
    func removeAccount(accountKey: String, expectedActive: Bool) -> AccountRemovalResult {
        AccountRemovalResult(credentialCleanupComplete: true)
    }
}
