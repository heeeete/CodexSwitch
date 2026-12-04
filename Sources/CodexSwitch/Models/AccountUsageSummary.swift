import Foundation

// 메뉴바와 계정 목록에서 같은 사용량 창·원본 기록 시각을 표시한다.
struct AccountUsageSummary {
    let menuBarText: String
    let menuText: String

    init(account: CodexAccount, now: Date = Date()) {
        let windows = [account.lastUsage?.primary, account.lastUsage?.secondary]
            .compactMap { $0 }
            .compactMap { UsageMeter(window: $0, now: now) }
            .sorted { $0.windowMinutes < $1.windowMinutes }

        guard !windows.isEmpty else {
            menuBarText = L10n.text("사용량 —")
            menuText = L10n.text("사용량 정보 없음")
            return
        }

        // 초기화 시각이 지난 저장 값은 새 데이터 없이 100%로 추정하지 않는다.
        menuBarText = windows.map { meter in
            let label = meter.windowMinutes == 10_080 ? L10n.text("주간") : meter.label
            return "\(label) \(meter.remainingText)"
        }.joined(separator: " · ")
        // 계정 목록에는 모델별 주간 한도도 이어 붙이고, 좁은 메뉴 막대에는 전체 한도만 둔다.
        let scoped = (account.lastUsage?.scoped ?? []).compactMap { UsageMeter(window: $0, now: now) }
        // 새로고침으로 다시 조회할 수 있는 Claude만 재조회를 안내하고, 사용해야 새 기록이 생기는 Codex는 사실만 알린다.
        let expiredFormat = account.authMode == "claude" ? "%@ 재조회 필요" : "%@ 초기화 지남"
        let usage = (windows + scoped).map { meter in
            let label = meter.scope ?? (meter.windowMinutes == 10_080 ? L10n.text("주간") : meter.label)
            return meter.isExpired ? L10n.text(expiredFormat, String(label)) : L10n.text("%@ %@%% 남음", String(label), String(meter.remainingPercent))
        }.joined(separator: " · ")
        menuText = "\(usage) · \(Self.ageText(timestamp: account.lastUsageAt, now: now))"
    }

    // 파일을 다시 읽은 시각(refreshedAt)과 사용량 자체가 기록된 시각을 혼동하지 않는다.
    private static func ageText(timestamp: Int64?, now: Date) -> String {
        guard let timestamp else { return L10n.text("조회 시각 없음") }
        let age = max(0, now.timeIntervalSince1970 - TimeInterval(timestamp))
        switch age {
        case ..<60: return L10n.text("방금")
        case ..<3_600: return L10n.text("%@분 전", String(Int(age / 60)))
        case ..<86_400: return L10n.text("%@시간 전", String(Int(age / 3_600)))
        default: return L10n.text("%@일 전", String(Int(age / 86_400)))
        }
    }
}
