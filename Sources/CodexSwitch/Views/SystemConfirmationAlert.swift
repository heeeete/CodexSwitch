import AppKit

// 안정적인 부모 창이 없는 메뉴바 앱의 확인 작업은 독립적인 app-modal alert로 처리한다.
@MainActor
enum SystemConfirmationAlert {
    static func present(
        title: String,
        message: String,
        confirmTitle: String,
        confirmIsDestructive: Bool = false,
        cancelTitle: String = L10n.text("취소"),
        runModal: ((NSAlert) -> NSApplication.ModalResponse)? = nil
    ) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message

        // 첫 번째 버튼을 확인 응답으로 고정해 runModal 반환값과 직접 대응시킨다.
        let confirmButton = alert.addButton(withTitle: confirmTitle)
        confirmButton.hasDestructiveAction = confirmIsDestructive
        alert.addButton(withTitle: cancelTitle)

        if let runModal { return runModal(alert) == .alertFirstButtonReturn }
        // 메뉴가 닫힌 뒤의 메뉴바 앱은 비활성 상태라, 먼저 활성화하지 않으면 확인창이 키 입력(Return·Esc)을 받지 못한다.
        let previousApp = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let confirmed = alert.runModal() == .alertFirstButtonReturn
        // 확인창 때문에 가져온 포커스는 쓰던 앱으로 돌려주고, 설정 창을 보던 중이었다면 그대로 둔다.
        if let previousApp, previousApp != .current { previousApp.activate(options: []) }
        return confirmed
    }
}
