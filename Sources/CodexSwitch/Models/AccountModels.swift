import Foundation

// codex-auth가 관리하는 로컬 registry.json의 필요한 필드만 디코딩한다.
struct AccountRegistry: Decodable, Sendable {
    let schemaVersion: Int
    let activeAccountKey: String?
    var activeAccountActivatedAtMS: Int64? = nil
    let api: APIConfiguration?
    var accounts: [CodexAccount]

    static let empty = AccountRegistry(
        schemaVersion: 3,
        activeAccountKey: nil,
        api: nil,
        accounts: []
    )

    init(
        schemaVersion: Int,
        activeAccountKey: String?,
        api: APIConfiguration?,
        accounts: [CodexAccount]
    ) {
        self.schemaVersion = schemaVersion
        self.activeAccountKey = activeAccountKey
        self.api = api
        self.accounts = accounts
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case activeAccountKey = "active_account_key"
        case activeAccountActivatedAtMS = "active_account_activated_at_ms"
        case api
        case accounts
    }
}

// stable codex-auth가 registry에 저장하는 API 사용 설정이다.
struct APIConfiguration: Decodable, Sendable {
    let usage: Bool
    let account: Bool
}

// 인증 토큰을 제외한 계정 표시용 메타데이터다.
struct CodexAccount: Decodable, Identifiable, Sendable {
    let accountKey: String
    let email: String
    let alias: String?
    let accountName: String?
    let plan: String?
    let authMode: String?
    let lastUsedAt: Int64?
    var lastUsageAt: Int64?
    var lastUsage: UsageSnapshot?
    // 표시할 사용량이 없을 때 원인과 다음 행동을 안내하며 registry에는 저장하지 않는다.
    var usageIssues: [any Error] = []

    var id: String { accountKey }

    var displayName: String {
        let trimmedAlias = alias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedAlias.isEmpty {
            return trimmedAlias
        }

        let trimmedAccountName = accountName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedAccountName.isEmpty {
            return trimmedAccountName
        }

        return email
    }

    var displayPlan: String {
        let usagePlan = lastUsage?.planType?.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedPlan = plan?.trimmingCharacters(in: .whitespacesAndNewlines)
        // helper가 알 수 없는 플랜을 반환한 경우 registry의 원본 플랜을 보존한다.
        let meaningfulUsagePlan = usagePlan?.lowercased() == "unknown" ? nil : usagePlan
        guard let resolvedPlan = [meaningfulUsagePlan, storedPlan]
            .compactMap({ $0 })
            .first(where: { !$0.isEmpty }) else {
            return "Unknown"
        }

        // Claude의 Pro는 Codex Pro 배율 표기를 적용하지 않는다.
        if authMode == "claude" {
            return resolvedPlan.prefix(1).uppercased() + resolvedPlan.dropFirst()
        }

        // codex-auth의 Pro Lite/Pro 구분을 현재 Codex 사용량 배율로 표시한다.
        switch resolvedPlan.lowercased() {
        case "prolite":
            return "Pro ×5"
        case "pro":
            return "Pro ×20"
        case "go":
            return "Go"
        default:
            return resolvedPlan.prefix(1).uppercased() + resolvedPlan.dropFirst()
        }
    }

    var usageMeters: [UsageMeter] {
        guard let lastUsage else { return [] }
        return [lastUsage.primary, lastUsage.secondary]
            .compactMap { $0 }
            .compactMap { UsageMeter(window: $0) }
            .sorted { $0.windowMinutes < $1.windowMinutes }
    }

    enum CodingKeys: String, CodingKey {
        case accountKey = "account_key"
        case email
        case alias
        case accountName = "account_name"
        case plan
        case authMode = "auth_mode"
        case lastUsedAt = "last_used_at"
        case lastUsageAt = "last_usage_at"
        case lastUsage = "last_usage"
    }
}

// 사용량 응답은 세션 창과 주간 창을 최대 두 개까지 보관한다.
struct UsageSnapshot: Codable, Sendable {
    let primary: UsageWindow?
    let secondary: UsageWindow?
    let planType: String?
    // Claude가 특정 모델에만 따로 거는 주간 한도이며 없는 서비스에서는 비어 있다.
    var scoped: [UsageWindow]? = nil

    enum CodingKeys: String, CodingKey {
        case primary
        case secondary
        case planType = "plan_type"
        case scoped
    }
}

struct UsageWindow: Codable, Sendable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt: Int64?
    // 모델별 한도일 때만 그 모델의 표시 이름을 담는다.
    var scope: String? = nil

    enum CodingKeys: String, CodingKey {
        case usedPercent = "used_percent"
        case windowMinutes = "window_minutes"
        case resetsAt = "resets_at"
        case scope
    }
}

// 화면에서 사용할 남은 비율과 창 이름을 원본 사용량에서 계산한다.
struct UsageMeter: Identifiable, Equatable, Sendable {
    let windowMinutes: Int
    let remainingPercent: Int
    let resetsAt: Date?
    // 모델별 한도는 같은 기간의 전체 한도와 구분되도록 모델 이름을 함께 가진다.
    let scope: String?
    // 초기화 시각이 지나 저장된 값이 더는 현재 사용량이 아닌 창이다.
    let isExpired: Bool

    var id: String { "\(windowMinutes)|\(scope ?? "")" }

    init?(window: UsageWindow, now: Date = Date()) {
        guard let windowMinutes = window.windowMinutes else { return nil }

        self.windowMinutes = windowMinutes
        scope = window.scope
        let resetDate = window.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }

        // 이미 끝난 창은 회복된 값(100%)으로 두되 만료로 표시하고, 과거 재설정 시각은 숨긴다.
        if let resetDate, resetDate <= now {
            remainingPercent = 100
            resetsAt = nil
            isExpired = true
        } else {
            remainingPercent = max(0, min(100, Int((100 - window.usedPercent).rounded())))
            resetsAt = resetDate
            isExpired = false
        }
    }

    // 초기화가 지난 값은 새 기록 없이 100%로 단정하지 않도록, 화면에는 숫자 대신 빈 값으로 표시한다.
    var remainingText: String { isExpired ? "—" : "\(remainingPercent)%" }

    var label: String {
        switch windowMinutes {
        case ...360:
            return "5h"
        case 9_000...11_000:
            return "7d"
        default:
            let hours = max(1, windowMinutes / 60)
            return "\(hours)h"
        }
    }

    var displayTitle: String {
        // 모델별 주간 한도는 "Fable 주간 잔여량"처럼 모델 이름을 앞에 붙인다.
        if let scope { return L10n.text("%@ 주간 잔여량", scope) }
        switch windowMinutes {
        case 300: return L10n.text("5시간 잔여량")
        case 10_080: return L10n.text("주간 잔여량")
        default: return L10n.text("%@ 잔여량", String(label))
        }
    }

    // 이번 주기에 쓴 평균 속도를 초기화 시각까지 이어, 그때 남을 양이나 바닥나는 시점을 예측한다.
    func forecast(at now: Date = Date()) -> UsageForecast? {
        guard windowMinutes == 10_080, !isExpired, remainingPercent > 0, let resetsAt else { return nil }
        let left = resetsAt.timeIntervalSince(now)
        let elapsed = TimeInterval(windowMinutes * 60) - left
        // 주기 초반에는 조금만 써도 예측이 크게 흔들려 하루가 지난 뒤부터 계산한다.
        guard left > 0, elapsed >= 86_400 else { return nil }
        let pace = Double(100 - remainingPercent) / elapsed
        let remaining = Int((Double(remainingPercent) - pace * left).rounded())
        // 남을 양이 1% 미만이면 여유로 보지 않고 바닥나는 시점을 알린다.
        if remaining >= 1 { return .remainsAtReset(percent: remaining) }
        return .runsOut(after: min(left, Double(remainingPercent) / pace))
    }

    // 그날 처음 읽은 값과 비교해 오늘 쓴 양을 구하며, 이번 주기가 오늘 시작됐다면 쓴 양 전체가 오늘 몫이다.
    func usedToday(baseline: DailyUsageBaseline?, at now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard windowMinutes == 10_080, !isExpired else { return nil }
        let used = 100 - remainingPercent
        if let resetsAt,
           resetsAt.addingTimeInterval(-TimeInterval(windowMinutes * 60)) >= calendar.startOfDay(for: now) {
            return used
        }
        guard let baseline, baseline.day == DailyUsageBaseline.day(now, calendar: calendar) else { return nil }
        return max(0, used - baseline.usedPercent)
    }

    // 정확한 reset timestamp를 메뉴에 맞는 짧은 남은 시간으로 바꾼다.
    func resetCountdown(at now: Date = Date()) -> String? {
        guard let resetsAt else { return nil }
        let totalSeconds = max(0, Int(resetsAt.timeIntervalSince(now)))
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60

        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        if minutes > 0 {
            return "\(minutes)m"
        }
        return totalSeconds > 0 ? "<1m" : "0m"
    }
}

// 주간 사용량 예측 결과이며, 초기화 때 남을 양(여유)과 그 전에 바닥나는 경우(부족)를 구분한다.
enum UsageForecast: Equatable, Sendable {
    case remainsAtReset(percent: Int)
    case runsOut(after: TimeInterval)

    // 바닥날 때까지 남은 기간을 일·시간으로, 하루 미만은 시간·분으로 표시한다.
    static func durationText(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int((interval / 60).rounded()))
        if minutes >= 1_440 { return L10n.text("%@일 %@시간", String(minutes / 1_440), String(minutes % 1_440 / 60)) }
        if minutes >= 60 { return L10n.text("%@시간 %@분", String(minutes / 60), String(minutes % 60)) }
        return L10n.text("%@분", String(minutes))
    }
}

// 오늘 사용량의 기준으로 삼는, 그날 처음 읽은 주간 사용량이다.
struct DailyUsageBaseline: Codable, Equatable, Sendable {
    let day: String
    let usedPercent: Int

    // 날짜가 바뀌었는지는 사용자의 현지 달력 기준 연-월-일로 판단한다.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    // 계정별 주간 막대마다 그날의 첫 값을 남기고, 사라진 계정의 기록은 함께 버린다.
    static func updated(
        _ stored: [String: [String: DailyUsageBaseline]], accounts: [CodexAccount],
        now: Date, calendar: Calendar = .current
    ) -> [String: [String: DailyUsageBaseline]] {
        let today = day(now, calendar: calendar)
        var result: [String: [String: DailyUsageBaseline]] = [:]
        for account in accounts {
            var baselines = stored[account.id] ?? [:]
            // Claude의 저장된 값은 어제 조회한 것일 수 있어 오늘 실제로 조회한 값만 기준으로 삼는다.
            // Codex의 값은 이 Mac에서 마지막으로 쓴 시점의 기록이라, 어제 것이어도 그대로 오늘의 시작값이다.
            let isUsable = account.authMode != "claude" || account.lastUsageAt.map {
                day(Date(timeIntervalSince1970: TimeInterval($0)), calendar: calendar) == today
            } ?? false
            let windows = [account.lastUsage?.primary, account.lastUsage?.secondary].compactMap { $0 }
                + (account.lastUsage?.scoped ?? [])
            for meter in windows.compactMap({ UsageMeter(window: $0, now: now) })
            where isUsable && meter.windowMinutes == 10_080 && !meter.isExpired {
                let used = 100 - meter.remainingPercent
                // 같은 날 값이 줄었다면 초기화된 것이므로 줄어든 값부터 다시 센다.
                if let existing = baselines[meter.id], existing.day == today, existing.usedPercent <= used { continue }
                baselines[meter.id] = DailyUsageBaseline(day: today, usedPercent: used)
            }
            if !baselines.isEmpty { result[account.id] = baselines }
        }
        return result
    }
}

// 화면 동작은 변하지 않는 account_key를 식별자로 사용한다.
struct AccountListItem: Identifiable, Sendable {
    let account: CodexAccount
    let refreshedAt: Date?
    // 오늘 쓴 양을 계산할 기준값이며 주간 막대의 식별자로 찾는다.
    let dailyBaselines: [String: DailyUsageBaseline]

    // 사용량 원본 시각과 별개로 앱이 조회를 완료한 시각을 표시한다.
    init(account: CodexAccount, refreshedAt: Date? = nil, dailyBaselines: [String: DailyUsageBaseline] = [:]) {
        self.account = account
        self.refreshedAt = refreshedAt
        self.dailyBaselines = dailyBaselines
    }

    var id: String { account.id }
}
