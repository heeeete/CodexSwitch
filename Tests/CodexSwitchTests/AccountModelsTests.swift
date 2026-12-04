import Foundation
import XCTest
@testable import CodexSwitch

final class AccountModelsTests: LocalizedTestCase {
    // 실제 registry 구조와 같은 fixture가 필요한 필드를 올바르게 읽는지 확인한다.
    func testRegistryDecodingAndUsageMapping() throws {
        let json = #"""
        {
          "schema_version": 3,
          "active_account_key": "account-a",
          "api": {
            "usage": false,
            "account": false
          },
          "accounts": [
            {
              "account_key": "account-a",
              "email": "person@example.com",
              "alias": "Work",
              "account_name": null,
              "plan": "pro",
              "auth_mode": "chatgpt",
              "last_used_at": 1700000000,
              "last_usage_at": 1700000001,
              "last_usage": {
                "plan_type": "pro",
                "primary": {
                  "used_percent": 7.5,
                  "window_minutes": 300,
                  "resets_at": 2100000300
                },
                "secondary": {
                  "used_percent": 41.25,
                  "window_minutes": 10080,
                  "resets_at": 2100600000
                }
              }
            }
          ]
        }
        """#

        let registry = try JSONDecoder().decode(
            AccountRegistry.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(registry.schemaVersion, 3)
        XCTAssertEqual(registry.activeAccountKey, "account-a")
        XCTAssertEqual(registry.api?.usage, false)
        XCTAssertEqual(registry.api?.account, false)
        XCTAssertEqual(registry.accounts.first?.displayName, "Work")
        XCTAssertEqual(registry.accounts.first?.displayPlan, "Pro ×20")
        XCTAssertEqual(registry.accounts.first?.usageMeters.map(\.label), ["5h", "7d"])
        XCTAssertEqual(registry.accounts.first?.usageMeters.map(\.remainingPercent), [93, 59])
    }

    // 표시 이름은 별칭, 계정명, 이메일 순서로 선택한다.
    func testDisplayNameFallback() throws {
        let json = #"""
        {
          "account_key": "account-b",
          "email": "fallback@example.com",
          "alias": "",
          "account_name": "Personal",
          "plan": null,
          "last_used_at": null,
          "last_usage_at": null,
          "last_usage": null
        }
        """#

        let account = try JSONDecoder().decode(
            CodexAccount.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(account.displayName, "Personal")
        XCTAssertEqual(account.displayPlan, "Unknown")
        XCTAssertTrue(account.usageMeters.isEmpty)
    }

    // 최신 사용량의 Pro Lite 플랜은 저장된 플랜보다 우선하며 5배 배율로 표시한다.
    func testUsagePlanOverridesStoredPlan() throws {
        let json = #"""
        {
          "account_key": "account-c",
          "email": "prolite@example.com",
          "alias": null,
          "account_name": null,
          "plan": "pro",
          "last_used_at": null,
          "last_usage_at": 1700000001,
          "last_usage": {
            "plan_type": "prolite",
            "primary": null,
            "secondary": null
          }
        }
        """#

        let account = try JSONDecoder().decode(
            CodexAccount.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(account.displayPlan, "Pro ×5")
    }

    // helper의 unknown 플랜은 registry에 저장된 Go 플랜을 가리지 않는다.
    func testStoredGoPlanUsedWhenUsagePlanIsUnknown() throws {
        let json = #"""
        {
          "account_key": "account-go",
          "email": "go@example.com",
          "alias": null,
          "account_name": null,
          "plan": "go",
          "last_used_at": null,
          "last_usage_at": 2100000000,
          "last_usage": {
            "plan_type": "unknown",
            "primary": null,
            "secondary": null
          }
        }
        """#

        let account = try JSONDecoder().decode(
            CodexAccount.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(account.displayPlan, "Go")
    }

    // window_minutes가 null인 창은 registry 디코딩을 막지 않고 미터에서 제외한다.
    func testNullWindowMinutesOmittedFromUsageMeters() throws {
        let json = #"""
        {
          "schema_version": 3,
          "active_account_key": "account-null-window",
          "api": null,
          "accounts": [
            {
              "account_key": "account-null-window",
              "email": "null-window@example.com",
              "alias": null,
              "account_name": null,
              "plan": "go",
              "last_used_at": null,
              "last_usage_at": 2100000000,
              "last_usage": {
                "plan_type": "go",
                "primary": {
                  "used_percent": 5,
                  "window_minutes": null,
                  "resets_at": 2100000300
                },
                "secondary": {
                  "used_percent": 25,
                  "window_minutes": 10080,
                  "resets_at": 2100600000
                }
              }
            }
          ]
        }
        """#

        let registry = try JSONDecoder().decode(
            AccountRegistry.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(registry.accounts.first?.usageMeters.map(\.label), ["7d"])
        XCTAssertEqual(registry.accounts.first?.usageMeters.map(\.remainingPercent), [75])
    }

    // 재설정 시각이 지난 창은 값을 회복된 것으로 두되 만료로 표시하고 과거 시각을 노출하지 않는다.
    func testExpiredUsageWindowShowsFullRemainingWithoutResetDate() throws {
        let window = UsageWindow(
            usedPercent: 78,
            windowMinutes: 300,
            resetsAt: 100
        )

        let meter = try XCTUnwrap(
            UsageMeter(window: window, now: Date(timeIntervalSince1970: 200))
        )

        XCTAssertEqual(meter.remainingPercent, 100)
        XCTAssertNil(meter.resetsAt)
        // 화면에는 새 기록 없이 100%로 단정하지 않도록 숫자 대신 빈 값으로 표시한다.
        XCTAssertTrue(meter.isExpired)
        XCTAssertEqual(meter.remainingText, "—")
        let current = try XCTUnwrap(UsageMeter(window: window, now: Date(timeIntervalSince1970: 99)))
        XCTAssertFalse(current.isExpired)
        XCTAssertEqual(current.remainingText, "22%")
    }

    // 정확한 reset timestamp를 일·시간·분 단위의 짧은 카운트다운으로 표시한다.
    func testResetCountdownUsesCompactUnits() throws {
        let resetDate = Date(timeIntervalSince1970: 2_000_000)
        let window = UsageWindow(
            usedPercent: 41,
            windowMinutes: 10_080,
            resetsAt: Int64(resetDate.timeIntervalSince1970)
        )
        let meter = try XCTUnwrap(
            UsageMeter(
                window: window,
                now: resetDate.addingTimeInterval(-(6 * 86_400 + 18 * 3_600))
            )
        )

        XCTAssertEqual(
            meter.resetCountdown(at: resetDate.addingTimeInterval(-(6 * 86_400 + 18 * 3_600))),
            "6d 18h"
        )
        XCTAssertEqual(
            meter.resetCountdown(at: resetDate.addingTimeInterval(-(4 * 3_600 + 12 * 60))),
            "4h 12m"
        )
        XCTAssertEqual(meter.resetCountdown(at: resetDate.addingTimeInterval(-(42 * 60))), "42m")
        XCTAssertEqual(meter.resetCountdown(at: resetDate.addingTimeInterval(-30)), "<1m")
        XCTAssertEqual(meter.resetCountdown(at: resetDate.addingTimeInterval(1)), "0m")
    }

    // 예측은 주간 창에서 하루가 지난 뒤에만 계산하며, 평균 속도로 초기화 때 남을 양이나 바닥나는 시점을 알린다.
    func testForecastProjectsAveragePaceToReset() throws {
        let now = Date(timeIntervalSince1970: 2_000_000)
        func meter(minutes: Int = 10_080, used: Double, seconds: Int64?) throws -> UsageMeter {
            try XCTUnwrap(UsageMeter(window: UsageWindow(
                usedPercent: used, windowMinutes: minutes,
                resetsAt: seconds.map { Int64(now.timeIntervalSince1970) + $0 }
            ), now: now))
        }
        let twoDays: Int64 = 2 * 86_400
        XCTAssertEqual(try meter(used: 0, seconds: twoDays).forecast(at: now), .remainsAtReset(percent: 100))
        XCTAssertEqual(try meter(used: 50, seconds: twoDays).forecast(at: now), .remainsAtReset(percent: 30))
        // 남을 양이 1% 미만으로 떨어지는 경계에서 여유가 부족으로 바뀐다.
        XCTAssertEqual(try meter(used: 71, seconds: twoDays).forecast(at: now), .remainsAtReset(percent: 1))
        guard case .runsOut(let boundary)? = try meter(used: 72, seconds: twoDays).forecast(at: now),
              case .runsOut(let after)? = try meter(used: 75, seconds: twoDays).forecast(at: now) else {
            return XCTFail("평균 속도로 초기화 전에 바닥나는 경우를 부족으로 알려야 함")
        }
        XCTAssertEqual(boundary, 168_000, accuracy: 1)
        XCTAssertEqual(after, 144_000, accuracy: 1)
        XCTAssertEqual(UsageForecast.durationText(after), "1일 16시간")
        XCTAssertEqual(UsageForecast.durationText(4 * 3_600 + 12 * 60), "4시간 12분")
        XCTAssertEqual(UsageForecast.durationText(42 * 60), "42분")
        XCTAssertEqual(UsageForecast.durationText(10), "1분")
        // 주기 첫 하루, 이미 바닥난 값, 5시간 창, 초기화 시각이 없거나 지난 값은 예측하지 않는다.
        XCTAssertNotNil(try meter(used: 10, seconds: 6 * 86_400).forecast(at: now))
        XCTAssertNil(try meter(used: 10, seconds: 6 * 86_400 + 1).forecast(at: now))
        XCTAssertNil(try meter(used: 100, seconds: twoDays).forecast(at: now))
        XCTAssertNil(try meter(minutes: 300, used: 50, seconds: 3_600).forecast(at: now))
        XCTAssertNil(try meter(used: 50, seconds: nil).forecast(at: now))
        XCTAssertNil(try meter(used: 50, seconds: -1).forecast(at: now))
        UserDefaults.standard.set("en", forKey: L10n.preferenceKey)
        XCTAssertEqual(UsageForecast.durationText(after), "1d 16h")
        XCTAssertEqual(L10n.text("%@%% 사용 · 오늘 %@%%", "50", "12"), "50% used · 12% today")
    }

    // 오늘 쓴 양은 그날 처음 읽은 값과의 차이이며, 이번 주기가 오늘 시작됐다면 쓴 양 전체다.
    func testUsedTodayComparesWithFirstReadingOfTheDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        // 2_000_000은 UTC로 그날 03:33이라 자정은 12_800초 전이다.
        let now = Date(timeIntervalSince1970: 2_000_000)
        let today = DailyUsageBaseline.day(now, calendar: calendar)
        func meter(minutes: Int = 10_080, used: Double = 50, seconds: Int64? = 2 * 86_400) throws -> UsageMeter {
            try XCTUnwrap(UsageMeter(window: UsageWindow(
                usedPercent: used, windowMinutes: minutes,
                resetsAt: seconds.map { Int64(now.timeIntervalSince1970) + $0 }
            ), now: now))
        }
        func usedToday(_ meter: UsageMeter, _ baseline: DailyUsageBaseline?) -> Int? {
            meter.usedToday(baseline: baseline, at: now, calendar: calendar)
        }
        XCTAssertEqual(usedToday(try meter(), DailyUsageBaseline(day: today, usedPercent: 38)), 12)
        XCTAssertEqual(usedToday(try meter(), DailyUsageBaseline(day: today, usedPercent: 60)), 0)
        XCTAssertNil(usedToday(try meter(), DailyUsageBaseline(day: "1970-1-23", usedPercent: 38)))
        XCTAssertNil(usedToday(try meter(), nil))
        // 초기화 시각이 없는 기록도 기준값이 있으면 계산한다.
        XCTAssertEqual(usedToday(try meter(seconds: nil), DailyUsageBaseline(day: today, usedPercent: 38)), 12)
        // 주기가 오늘 자정 이후에 시작됐다면 기준값과 상관없이 쓴 양 전체가 오늘 몫이다.
        XCTAssertEqual(usedToday(try meter(seconds: 7 * 86_400 - 12_800), nil), 50)
        XCTAssertNil(usedToday(try meter(seconds: 7 * 86_400 - 12_801), nil))
        XCTAssertNil(usedToday(try meter(minutes: 300, seconds: 3_600), DailyUsageBaseline(day: today, usedPercent: 38)))
        XCTAssertNil(usedToday(try meter(seconds: -1), DailyUsageBaseline(day: today, usedPercent: 38)))
    }

    // 기준값은 주간 막대마다 그날 처음 읽은 값으로 남기고, 날짜가 바뀌거나 값이 줄면 다시 잡는다.
    func testDailyBaselineKeepsFirstReadingOfTheDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 2_000_000)
        let reset = Int64(now.timeIntervalSince1970) + 2 * 86_400
        func account(_ key: String, weekly: Double, model: Double? = nil, reset: Int64 = reset,
                     claudeCheckedAt: Date? = nil) throws -> CodexAccount {
            var scoped: [[String: Any]] = []
            if let model {
                scoped.append(["used_percent": model, "window_minutes": 10_080, "resets_at": reset, "scope": "Fable"])
            }
            var fields: [String: Any] = ["account_key": key, "email": "\(key)@example.com"]
            if let claudeCheckedAt {
                fields["auth_mode"] = "claude"
                fields["last_usage_at"] = Int64(claudeCheckedAt.timeIntervalSince1970)
            }
            let data = try JSONSerialization.data(withJSONObject: fields.merging([
                "last_usage": [
                    "primary": ["used_percent": 40, "window_minutes": 300, "resets_at": reset],
                    "secondary": ["used_percent": weekly, "window_minutes": 10_080, "resets_at": reset],
                    "scoped": scoped
                ]
            ]) { $1 })
            return try JSONDecoder().decode(CodexAccount.self, from: data)
        }
        func update(_ stored: [String: [String: DailyUsageBaseline]], _ accounts: [CodexAccount],
                    at date: Date = now) -> [String: [String: DailyUsageBaseline]] {
            DailyUsageBaseline.updated(stored, accounts: accounts, now: date, calendar: calendar)
        }
        let today = DailyUsageBaseline.day(now, calendar: calendar)
        // 5시간 창은 남기지 않고 주간과 모델별 주간만 남긴다.
        let first = update([:], [try account("a", weekly: 38, model: 11), try account("b", weekly: 5)])
        XCTAssertEqual(first["a"], ["10080|": DailyUsageBaseline(day: today, usedPercent: 38),
                                    "10080|Fable": DailyUsageBaseline(day: today, usedPercent: 11)])
        XCTAssertEqual(first["b"], ["10080|": DailyUsageBaseline(day: today, usedPercent: 5)])
        // 같은 날 값이 늘면 처음 값을 유지하고, 줄면 줄어든 값부터 다시 세며, 사라진 계정은 버린다.
        let later = update(first, [try account("a", weekly: 50, model: 4)], at: now.addingTimeInterval(3_600))
        XCTAssertEqual(later, ["a": ["10080|": DailyUsageBaseline(day: today, usedPercent: 38),
                                     "10080|Fable": DailyUsageBaseline(day: today, usedPercent: 4)]])
        // 다음 날 처음 읽은 값이 새 기준이 된다.
        let tomorrow = now.addingTimeInterval(86_400)
        let next = update(later, [try account("a", weekly: 50, model: 4)], at: tomorrow)
        XCTAssertEqual(next["a"]?["10080|"], DailyUsageBaseline(day: DailyUsageBaseline.day(tomorrow, calendar: calendar), usedPercent: 50))
        // 초기화 시각이 지난 값은 현재 사용량이 아니므로 기준을 바꾸지 않는다.
        let expired = update(later, [try account("a", weekly: 90, reset: Int64(now.timeIntervalSince1970) - 1)], at: tomorrow)
        XCTAssertEqual(expired["a"]?["10080|"], DailyUsageBaseline(day: today, usedPercent: 38))
        // Claude는 어제 조회해 저장해 둔 값을 오늘의 기준으로 쓰지 않고, 오늘 조회한 값부터 기준으로 삼는다.
        let cached = update([:], [try account("c", weekly: 20, claudeCheckedAt: now.addingTimeInterval(-86_400))])
        XCTAssertNil(cached["c"])
        let fresh = update(cached, [try account("c", weekly: 50, claudeCheckedAt: now)])
        XCTAssertEqual(fresh["c"], ["10080|": DailyUsageBaseline(day: today, usedPercent: 50)])
    }

    // 기존 문구를 유지하면서 실제 조회 완료 시각을 기준으로 분·시간을 계산한다.
    func testAccountRefreshStatusAdvancesAtMinuteAndHourBoundaries() {
        let refreshedAt = Date(timeIntervalSince1970: 2_000_000)

        XCTAssertEqual(
            AccountRefreshStatus.text(
                since: refreshedAt,
                now: refreshedAt.addingTimeInterval(59)
            ),
            "방금 갱신"
        )
        XCTAssertEqual(
            AccountRefreshStatus.text(
                since: refreshedAt,
                now: refreshedAt.addingTimeInterval(60)
            ),
            "갱신 1분 전"
        )
        XCTAssertEqual(
            AccountRefreshStatus.text(
                since: refreshedAt,
                now: refreshedAt.addingTimeInterval(3_599)
            ),
            "갱신 59분 전"
        )
        XCTAssertEqual(
            AccountRefreshStatus.text(
                since: refreshedAt,
                now: refreshedAt.addingTimeInterval(3_600)
            ),
            "갱신 1시간 전"
        )
    }
}
