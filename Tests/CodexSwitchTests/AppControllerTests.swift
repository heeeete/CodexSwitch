import Darwin
import Foundation
import XCTest
@testable import CodexSwitch

final class AppControllerTests: XCTestCase {
    // NSWorkspace에 보이지 않는 Chromium 보조 프로세스를 실행 경로로 구분하고, 번들의 다른 도구나 다른 앱은 세지 않는다.
    func testFindsChromiumHelpersByExecutablePath() {
        let bundle = URL(fileURLWithPath: "/Applications/Fake.app", isDirectory: true)
        let helper = "/Applications/Fake.app/Contents/Frameworks/Fake Helper.app/Contents/MacOS/Fake Helper"
        let renderer = "/Applications/Fake.app/Contents/Frameworks/Fake Helper (Renderer).app/Contents/MacOS/Fake Helper (Renderer)"
        let others = [
            "/Applications/Fake.app/Contents/MacOS/Fake",
            "/Applications/Fake.app/Contents/Helpers/chrome-native-host",
            "/Applications/Fake.app/Contents/Frameworks/Electron Framework.framework/Helpers/chrome_crashpad_handler",
            "/Applications/Other.app/Contents/Frameworks/Fake Helper.app/Contents/MacOS/Fake Helper"
        ]
        XCTAssertFalse(ChatGPTAppController.hasRunningHelper(in: bundle, executableName: "Fake", among: others))
        XCTAssertTrue(ChatGPTAppController.hasRunningHelper(in: bundle, executableName: "Fake", among: others + [helper]))
        XCTAssertTrue(ChatGPTAppController.hasRunningHelper(in: bundle, executableName: "Fake", among: [renderer]))
    }

    // 실제 프로세스 목록을 읽을 수 있어야 하며, 테스트를 실행 중인 프로세스 자신이 그 안에 있다.
    func testRunningExecutablePathsIncludeCurrentProcess() {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = Int(proc_pidpath(getpid(), &buffer, UInt32(buffer.count)))
        XCTAssertGreaterThan(length, 0)
        let own = String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        XCTAssertTrue(ChatGPTAppController.runningExecutablePaths().contains(own))
    }
}
