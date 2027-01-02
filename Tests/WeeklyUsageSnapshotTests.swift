import Foundation

enum L10n {
    static let locale = Locale(identifier: "en_US")
    static func tr(_ text: String, _ arguments: CVarArg...) -> String { String(format: text, arguments: arguments) }
}

@main
struct WeeklyUsageSnapshotTests {
    static var assertions = 0

    static func expect(_ result: Bool, _ message: String) {
        guard result else { print("FAIL: \(message)"); exit(1) }
        assertions += 1
    }

    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        calendar.firstWeekday = 1
        func date(_ value: String) -> Date {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            guard let date = formatter.date(from: value) else { fatalError("Invalid fixture date") }
            return date
        }
        func bucket(_ value: String, _ tokens: Int) -> DailyTokenBucket {
            DailyTokenBucket(dayStart: date(value), tokens: tokens, billableTokens: tokens / 10)
        }

        let now = date("2026-09-10 13:00")
        let recent = WeeklyCardPeriod.lastSevenDays.interval(now: now, calendar: calendar)
        expect(recent.start == date("2026-09-04 00:00") && recent.end == date("2026-09-11 00:00"),
               "last seven days includes today and the six preceding local dates")
        let sunday = WeeklyCardPeriod.lastSevenDays.interval(now: date("2026-09-13 23:59"), calendar: calendar)
        expect(sunday.start == date("2026-09-07 00:00") && sunday.end == date("2026-09-14 00:00"),
               "Sunday includes the current day instead of selecting a completed week")
        let midnight = WeeklyCardPeriod.lastSevenDays.interval(now: date("2026-09-11 00:00"), calendar: calendar)
        expect(midnight.start == date("2026-09-05 00:00") && midnight.end == date("2026-09-12 00:00"),
               "the seven-day window advances at local midnight")

        let spring = WeeklyCardPeriod.lastSevenDays.interval(now: date("2026-03-09 12:00"), calendar: calendar)
        expect(spring.duration == 167 * 3600, "spring-forward week uses calendar arithmetic")
        let fall = WeeklyCardPeriod.lastSevenDays.interval(now: date("2026-11-02 12:00"), calendar: calendar)
        expect(fall.duration == 169 * 3600, "fall-back week uses calendar arithmetic")
        let springCard = WeeklyUsageSnapshot.make(buckets: [:], period: .lastSevenDays,
                                                   now: date("2026-03-09 12:00"), calendar: calendar)
        expect(springCard.days.count == 7 && Set(springCard.days.map(\.date)).count == 7,
               "DST week has exactly seven distinct daily buckets")
        expect(springCard.days.allSatisfy { calendar.component(.hour, from: $0.date) == 0 },
               "day labels stay at midnight across DST")

        let month = WeeklyCardPeriod.lastThirtyDays.interval(now: now, calendar: calendar)
        let year = WeeklyCardPeriod.thisYear.interval(now: now, calendar: calendar)
        expect(month.start == date("2026-08-12 00:00") && month.end == date("2026-09-11 00:00"),
               "last thirty days includes today and the 29 preceding local dates")
        let nextThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-09-11 00:00"), calendar: calendar)
        expect(nextThirtyDays.start == date("2026-08-13 00:00") && nextThirtyDays.end == date("2026-09-12 00:00"),
               "the thirty-day window advances one local date at midnight")
        let firstOfMonth = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-09-01 12:00"), calendar: calendar)
        expect(firstOfMonth.start == date("2026-08-03 00:00") && firstOfMonth.end == date("2026-09-02 00:00"),
               "the first of a month still includes thirty days")
        let leapThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2024-03-01 12:00"), calendar: calendar)
        let commonThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-03-01 12:00"), calendar: calendar)
        expect(leapThirtyDays.start == date("2024-02-01 00:00") && commonThirtyDays.start == date("2026-01-31 00:00"),
               "thirty days is independent of February's length")
        let springThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-03-09 12:00"), calendar: calendar)
        let fallThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-11-02 12:00"), calendar: calendar)
        expect(springThirtyDays.duration == 719 * 3600 && fallThirtyDays.duration == 721 * 3600,
               "thirty local dates allow shorter and longer daylight-saving days")
        let januaryThirtyDays = WeeklyCardPeriod.lastThirtyDays.interval(now: date("2026-01-10 12:00"), calendar: calendar)
        expect(januaryThirtyDays.start == date("2025-12-12 00:00") && januaryThirtyDays.end == date("2026-01-11 00:00"),
               "the thirty-day window includes December when viewed in January")
        expect(WeeklyCardPeriod.lastThirtyDays.needsExtendedHistory(now: date("2026-01-29 12:00"), calendar: calendar)
            && !WeeklyCardPeriod.lastThirtyDays.needsExtendedHistory(now: date("2026-01-30 12:00"), calendar: calendar),
               "thirty-day cards load older records until all thirty days fit in the retained year")
        let thirtyDayBounds = WeeklyUsageSnapshot.make(buckets: [.codex: [
            DailyTokenBucket(dayStart: date("2026-08-11 00:00"), tokens: 999, billableTokens: 999, dollars: 999, unpricedTokens: 0),
            DailyTokenBucket(dayStart: date("2026-08-12 00:00"), tokens: 10, billableTokens: 10, dollars: 1, unpricedTokens: 0),
            DailyTokenBucket(dayStart: date("2026-09-10 00:00"), tokens: 20, billableTokens: 20, dollars: 2, unpricedTokens: 0),
            DailyTokenBucket(dayStart: date("2026-09-11 00:00"), tokens: 999, billableTokens: 999, dollars: 999, unpricedTokens: 0)
        ]], period: .lastThirtyDays, now: now, calendar: calendar)
        expect(thirtyDayBounds.totalTokens == 30 && thirtyDayBounds.totalDollars == 3 && thirtyDayBounds.activeDays == 2,
               "token and API totals include both local-date boundaries and exclude older and future dates")
        expect(thirtyDayBounds.days.count == 30 && thirtyDayBounds.dateLabel == "Aug 12 – Sep 10, 2026"
            && thirtyDayBounds.durationLabel == "30 days",
               "headline dates and chart duration describe the same thirty-day window")
        expect(thirtyDayBounds.shareText().contains("30 days with AI")
            && thirtyDayBounds.shareText().contains("2 active days out of 30")
            && thirtyDayBounds.shareText(metric: .apiValue).contains("in 30 days"),
               "both sharing captions identify the rolling thirty-day period")
        expect(year.start == date("2026-01-01 00:00") && year.end == date("2026-09-11 00:00"),
               "this year begins January first and ends after today")
        expect(WeeklyCardPeriod.allCases.map(\.title) == ["Last 7 days", "Last 30 days", "Last 3 months", "This year", "Last year", "All time"],
               "period selection contains exactly the five agreed ranges")
        expect(WeeklyUsageSnapshot.make(buckets: [:], now: now, calendar: calendar).interval == recent,
               "the default snapshot covers the rolling seven-day window")
        let threeMonths = WeeklyCardPeriod.lastThreeMonths.interval(now: now, calendar: calendar)
        expect(threeMonths.start == date("2026-06-11 00:00") && threeMonths.end == date("2026-09-11 00:00"),
               "last three months is a rolling calendar window ending after today")
        let january = WeeklyCardPeriod.lastThreeMonths.interval(now: date("2026-01-10 12:00"), calendar: calendar)
        expect(january.start == date("2025-10-11 00:00") && january.end == date("2026-01-11 00:00"),
               "three months crosses New Year without dropping prior-year dates")
        let leapQuarter = WeeklyCardPeriod.lastThreeMonths.interval(now: date("2024-05-30 12:00"), calendar: calendar)
        expect(leapQuarter.start == date("2024-02-29 00:00"), "calendar month subtraction clamps correctly at leap February")
        expect(WeeklyCardPeriod.lastThreeMonths.needsExtendedHistory(now: date("2026-03-30 12:00"), calendar: calendar)
            && !WeeklyCardPeriod.lastThreeMonths.needsExtendedHistory(now: date("2026-03-31 12:00"), calendar: calendar),
               "older history loads only when the three-month range crosses the retained year")
        let quarter = WeeklyUsageSnapshot.make(buckets: [.codex: [
            bucket("2025-10-10 00:00", 999), bucket("2025-10-11 00:00", 10),
            bucket("2025-12-31 00:00", 20), bucket("2026-01-10 00:00", 30), bucket("2026-01-11 00:00", 999)
        ]], period: .lastThreeMonths, now: date("2026-01-10 12:00"), calendar: calendar)
        expect(quarter.totalTokens == 60 && quarter.days.count == 92 && quarter.activeDays == 3,
               "three-month totals include both boundaries and previous-year usage without future data")
        expect(quarter.shareText().contains("Three months with AI")
            && quarter.shareText(metric: .apiValue).contains("over the last 3 months"),
               "both captions identify the three-month period")
        expect(WeeklyValueMilestone.earned(dollars: 1000)?.headline(for: .lastThreeMonths) == "Four figures. 3 months.",
               "the earned money headline follows the three-month period")
        let leap = WeeklyUsageSnapshot.make(buckets: [:], period: .thisYear,
                                            now: date("2024-03-01 12:00"), calendar: calendar)
        expect(leap.days.count == 61 && leap.days.contains { $0.date == date("2024-02-29 00:00") },
               "year-to-date retains leap day")
        let dstMonth = WeeklyUsageSnapshot.make(buckets: [:], period: .lastThirtyDays,
                                                now: date("2026-03-09 12:00"), calendar: calendar)
        expect(dstMonth.days.count == 30 && Set(dstMonth.days.map(\.date)).count == 30
            && dstMonth.days.allSatisfy { calendar.component(.hour, from: $0.date) == 0 },
               "thirty distinct daily buckets stay on local midnights across daylight saving")
        let longHistory: [IslandProvider: [DailyTokenBucket]] = [
            .claude: [bucket("2022-01-01 00:00", 0), bucket("2024-02-29 12:00", 100),
                      bucket("2025-12-31 12:00", 200), bucket("2026-01-01 00:00", 300),
                      bucket("2026-08-31 00:00", 400), bucket("2026-09-01 00:00", 500),
                      bucket("2026-09-10 00:00", 600), bucket("2026-09-11 00:00", 999_999)],
            .codex: [bucket("2026-09-05 00:00", 700)]
        ]
        let allTime = WeeklyUsageSnapshot.make(buckets: longHistory, period: .allTime, now: now, calendar: calendar)
        let monthCard = WeeklyUsageSnapshot.make(buckets: longHistory, period: .lastThirtyDays, now: now, calendar: calendar)
        let yearCard = WeeklyUsageSnapshot.make(buckets: longHistory, period: .thisYear, now: now, calendar: calendar)
        expect(allTime.interval.start == date("2024-02-29 00:00") && allTime.totalTokens == 2800,
               "all time starts at the oldest positive record and rejects future data")
        expect(allTime.days.last?.date == date("2026-09-10 00:00") && allTime.activeDays == 7,
               "all-time activity counts only days with usage")
        expect(monthCard.days.count == 30 && monthCard.totalTokens == 2200 && monthCard.activeDays == 4,
               "thirty-day totals include the previous month and today's usage")
        expect(yearCard.days.count == 253 && yearCard.totalTokens == 2500,
               "year totals exclude prior years without losing January usage")
        let filteredHistory = WeeklyUsageSnapshot.make(buckets: longHistory, included: [.codex], period: .allTime,
                                                       now: now, calendar: calendar)
        expect(filteredHistory.interval.start == date("2026-09-05 00:00") && filteredHistory.totalTokens == 700,
               "all-time range and totals follow selected providers")
        let emptyHistory = WeeklyUsageSnapshot.make(buckets: longHistory, included: [], period: .allTime,
                                                    now: now, calendar: calendar)
        expect(emptyHistory.days.count == 1 && emptyHistory.totalTokens == 0,
               "empty all-time selections have a finite one-day range")
        expect(allTime.dateLabel.contains("2024") && allTime.dateLabel.contains("2026"),
               "all-time date range prints both years")
        for card in [monthCard, yearCard, allTime] {
            expect(card.chartPointIndices.first == 0 && card.chartPointIndices.last == card.days.count
                && card.chartPointIndices.count <= 67,
                   "long-range chart keeps both endpoints with bounded drawing work")
            expect(card.chartLabelDayIndices.count <= 5 && card.chartLabelDayIndices.allSatisfy { card.days.indices.contains($0) },
                   "long-range date labels stay sparse and inside the selected range")
            expect(card.cumulativeValues(for: .claude, metric: .tokens).last == Double(card.providers.first { $0.provider == .claude }?.tokens ?? 0),
                   "cumulative chart ends at the complete provider total")
            expect(!card.shareText().contains("My week") && !card.shareText(metric: .apiValue).contains("in 7 days"),
                   "longer-period captions never describe a seven-day result")
        }
        expect(monthCard.shareText().contains("4 active days out of 30") && yearCard.shareText().contains("My year with AI"),
               "captions identify the selected range and active-day denominator")
        expect(WeeklyValueMilestone.earned(dollars: 1000)?.headline(for: .lastThirtyDays) == "Four figures. 30 days."
            && WeeklyValueMilestone.earned(dollars: 1000)?.headline(for: .allTime) == "Four-figure total.",
               "earned money headlines identify the selected period")
        let historicalEvent = TokenEvent(provider: .codex, timestamp: date("2024-02-29 12:00"), model: "gpt-5",
                                         inputTokens: 10, outputTokens: 2, cacheCreationTokens: 3, cacheReadTokens: 5)
        let completeCost = CostSummary.summarize(events: [historicalEvent], now: now, includeAllHistory: true)
        let boundedCost = CostSummary.summarize(events: [historicalEvent], now: now)
        expect(completeCost.dailyTokens.reduce(0) { $0 + $1.tokens } == 20 && boundedCost.dailyTokens.allSatisfy { $0.tokens == 0 },
               "on-demand history retains older years without expanding normal refresh history")
        expect(completeCost.today.tokens == 0 && completeCost.month.tokens == 0,
               "older history does not inflate current cost windows")

        let buckets: [IslandProvider: [DailyTokenBucket]] = [
            .claude: [bucket("2026-09-03 00:00", 99_000), bucket("2026-09-04 00:00", 100),
                      bucket("2026-09-04 15:00", 200), bucket("2026-09-10 00:00", 900),
                      bucket("2026-09-11 00:00", 99_000)],
            .codex: [bucket("2026-09-05 00:00", 500)],
            .grok: [bucket("2026-09-05 00:00", 1)],
            .antigravity: [bucket("2026-09-06 00:00", -500)]
        ]
        let summary = WeeklyUsageSnapshot.make(buckets: buckets, now: now, calendar: calendar)
        expect(summary.totalTokens == 1701, "all providers and cache tokens counted, boundaries excluded")
        expect(summary.days.first?.total == 300, "duplicate local-day buckets are combined")
        expect(summary.activeDays == 3, "active days counted across providers without duplication")
        expect(summary.peakDay?.date == date("2026-09-10 00:00"), "today's usage can be the peak day")
        expect(summary.days.count == 7 && summary.days.last?.total == 900
            && summary.dateLabel == "Sep 4 – Sep 10, 2026",
               "the card contains exactly seven days with today's total and the matching date range")
        expect(summary.providers.map(\.provider) == [.claude, .codex, .grok], "ranked provider mix excludes empty totals")
        expect(summary.percentLabel(for: 1) == "<1%", "small nonzero shares never read as zero")
        expect(summary.providers.reduce(0) { $0 + $1.tokens } == summary.days.reduce(0) { $0 + $1.total },
               "chart, legend and headline share one total")
        let filtered = WeeklyUsageSnapshot.make(buckets: buckets, included: [.codex], now: now, calendar: calendar)
        expect(filtered.totalTokens == 500 && filtered.activeDays == 1 && filtered.providers.count == 1,
               "provider selection filters every displayed statistic")
        let empty = WeeklyUsageSnapshot.make(buckets: buckets, included: [], now: now, calendar: calendar)
        expect(empty.totalTokens == 0 && empty.activeDays == 0 && empty.peakDay == nil && empty.days.count == 7,
               "empty selection preserves date structure without invented activity")

        let newYear = WeeklyUsageSnapshot.make(buckets: [.codex: [bucket("2025-12-31 00:00", 42)]],
                                                now: date("2026-01-05 10:00"), calendar: calendar)
        expect(newYear.totalTokens == 42, "January share includes previous-year history")
        expect(newYear.dateLabel.contains("2025") && newYear.dateLabel.contains("2026"),
               "cross-year cards print both years")
        expect(CostSummary.localHistoryDays(now: date("2026-01-02 10:00")) == 14,
               "log scans retain a complete prior week near New Year")
        let event = TokenEvent(provider: .codex, timestamp: date("2025-12-31 12:00"), model: "gpt-5",
                               inputTokens: 10, outputTokens: 2, cacheCreationTokens: 3, cacheReadTokens: 5)
        let future = TokenEvent(provider: .codex, timestamp: date("2026-01-03 12:00"), model: "gpt-5",
                                inputTokens: 1000, outputTokens: 0, cacheCreationTokens: 0, cacheReadTokens: 0)
        let cost = CostSummary.summarize(events: [event, future], now: date("2026-01-02 10:00"))
        expect(cost.dailyTokens.reduce(0) { $0 + $1.tokens } == 20, "cost pipeline retains December and rejects future events")
        expect(cost.dailyTokens.reduce(0) { $0 + $1.billableTokens } == 12, "cache-inclusive and billable totals stay distinct")

        expect(WeeklyUsageSnapshot.compactTokens(0).value == "0", "zero formatting")
        expect(WeeklyUsageSnapshot.compactTokens(999_999).unit == "M", "rounding promotes suffix instead of 1000K")
        expect(WeeklyUsageSnapshot.compactTokens(1_250_000_000).value == "1.3", "billions retain meaningful precision")
        let demo = WeeklyUsageSnapshot.make(buckets: buckets, now: now, calendar: calendar, isDemo: true, hasPartialRecords: true)
        expect(demo.shareText().contains("Demo week") && demo.shareText().contains("Partial local records"),
               "demo and incomplete sources remain labeled in shared copy")
        expect(summary.shareText().contains("Includes cache tokens") && summary.shareText().contains("https://codexisland.com"),
               "share caption defines the metric and provides a make-your-own path")

        let oldCache = Data("{\"dayStart\":0,\"tokens\":123,\"billableTokens\":12}".utf8)
        let restored = try JSONDecoder().decode(DailyTokenBucket.self, from: oldCache)
        expect(restored.tokens == 123 && restored.dollars == nil,
               "pre-price caches decode as unknown value, never a fabricated zero")
        expect(!summary.hasPricedUsage && summary.hasPartialPricing,
               "legacy token-only history does not become a zero-dollar card")
        let pricedBuckets: [IslandProvider: [DailyTokenBucket]] = [
            .claude: [DailyTokenBucket(dayStart: date("2026-09-04 00:00"), tokens: 100, billableTokens: 50,
                                      dollars: 1000.25, unpricedTokens: 0),
                      DailyTokenBucket(dayStart: date("2026-09-10 00:00"), tokens: 100, billableTokens: 50,
                                      dollars: 234.31, unpricedTokens: 0),
                      DailyTokenBucket(dayStart: date("2026-09-11 00:00"), tokens: 100, billableTokens: 50,
                                      dollars: 999, unpricedTokens: 0)],
            .codex: [DailyTokenBucket(dayStart: date("2026-09-05 00:00"), tokens: 900, billableTokens: 500,
                                     dollars: 45.50, unpricedTokens: 0)]
        ]
        let priced = WeeklyUsageSnapshot.make(buckets: pricedBuckets, now: now, calendar: calendar)
        expect(abs(priced.totalDollars - 1280.06) < 0.000001, "weekly API value sums same calendar days as tokens")
        expect(priced.hasPricedUsage && !priced.hasPartialPricing, "complete prices enable money spotlight")
        expect(priced.rankedProviders(for: .apiValue).first?.provider == .claude
            && priced.rankedProviders(for: .tokens).first?.provider == .codex,
               "provider ranking follows the chosen metric")
        let running = priced.cumulativeValues(for: .claude, metric: .apiValue)
        expect(running.count == 8 && running.first == 0 && abs((running.last ?? 0) - 1234.56) < 0.000001,
               "cumulative curve starts at zero and ends at the priced provider total")
        expect(zip(running, running.dropFirst()).allSatisfy { $0 <= $1 }, "empty days plateau in cumulative spending")
        let pricedSelection = WeeklyUsageSnapshot.make(buckets: pricedBuckets, included: [.codex], now: now, calendar: calendar)
        expect(pricedSelection.totalDollars == 45.50 && pricedSelection.totalTokens == 900,
               "provider filter changes dollars and tokens together")
        expect(priced.valueMilestone?.label == "$1K" && pricedSelection.valueMilestone == nil,
               "milestone reflects only the providers included in the card")
        expect(priced.tier(for: .apiValue) == .black && priced.tier(for: .tokens) == .white,
               "the spotlight selects independent money and token color thresholds")
        expect(pricedSelection.tier(for: .apiValue) == .white, "provider filtering recalculates the earned color")
        expect(priced.shareText(metric: .apiValue).contains("Black card")
            && priced.shareText(metric: .tokens).contains("White card"),
               "shared captions identify the same earned color as the card")
        for metric in WeeklyCardMetric.allCases {
            for tier in [WeeklyCardTier.black, .blue] {
                let minimum = tier.minimum(for: metric)
                let step = metric == .apiValue ? 0.001 : 1.0
                expect(WeeklyCardTier.earned(value: minimum, metric: metric) == tier
                    && WeeklyCardTier.earned(value: minimum - step, metric: metric) != tier,
                       "color tiers require the actual money or token threshold")
            }
            expect([Double.nan, .infinity, -1, 0].allSatisfy { WeeklyCardTier.earned(value: $0, metric: metric) == .white },
                   "missing or invalid usage cannot unlock a special color")
        }
        expect(WeeklyCardTier.black.minimum(for: .apiValue) == 1000 && WeeklyCardTier.blue.minimum(for: .apiValue) == 10_000,
               "money colors unlock at one thousand and ten thousand USD")
        expect(WeeklyCardTier.black.minimum(for: .tokens) == 100_000_000 && WeeklyCardTier.blue.minimum(for: .tokens) == 1_000_000_000,
               "token colors unlock at one hundred million and one billion")
        let beforeBlack = WeeklyUsageSnapshot.compactTokens(99_999_999)
        let beforeBlue = WeeklyUsageSnapshot.compactTokens(999_999_999)
        expect(beforeBlack.value + beforeBlack.unit == "99.9M" && beforeBlue.value + beforeBlue.unit == "999.9M",
               "compact token labels never imply a higher color tier through rounding")
        for (threshold, label) in [(100.0, "$100"), (1000, "$1K"), (10_000, "$10K"), (100_000, "$100K"),
                                   (1_000_000, "$1M"), (10_000_000, "$10M"), (100_000_000, "$100M"), (1_000_000_000, "$1B")] {
            expect(WeeklyValueMilestone.earned(dollars: threshold)?.label == label
                && WeeklyValueMilestone.earned(dollars: threshold - 0.001)?.label != label,
                   "milestones require the actual threshold, not a rounded display value")
        }
        expect([Double.nan, .infinity, -1, 0, 99.99].allSatisfy { WeeklyValueMilestone.earned(dollars: $0) == nil },
               "invalid prices and amounts below the first threshold never earn a badge")
        expect(priced.shareText(metric: .apiValue).hasPrefix("Four-figure week. My AI usage: $1,280.06 at API rates in 7 days."),
               "caption leads with the same earned title and amount as the image")
        let euroQuote = CurrencyQuote(currency: .eur, usdRate: 0.9)
        let germanQuote = CurrencyQuote(currency: .eur, usdRate: 0.9, locale: Locale(identifier: "de_DE"))
        expect(priced.shareText(metric: .apiValue, quote: germanQuote).contains("1.152,05 €")
            && priced.valueMilestone(for: germanQuote)?.label(in: .eur, locale: germanQuote.locale) == "1K €",
               "localized caption and badge keep the currency after the amount")
        let germanDollars = CurrencyQuote(currency: .usd, usdRate: 1, locale: Locale(identifier: "de_DE"))
        expect(priced.shareText(metric: .apiValue, quote: germanDollars).contains("1.280,06 $"),
               "USD respects the selected locale instead of bypassing currency formatting")
        expect(priced.shareText(metric: .apiValue, quote: euroQuote).contains("€1,152.05")
            && priced.shareText(metric: .apiValue, quote: euroQuote).contains("converted from USD")
            && !priced.shareText(metric: .apiValue, quote: euroQuote).contains("Four-figure week"),
               "converted caption uses selected currency without a misleading USD-sized headline")
        let wonQuote = CurrencyQuote(currency: .krw, usdRate: 1_300)
        let poundQuote = CurrencyQuote(currency: .gbp, usdRate: 0.5)
        expect(priced.valueMilestone(for: .usd)?.label(in: .usd) == "$1K"
            && priced.valueMilestone(for: wonQuote)?.label(in: .krw) == "₩1M"
            && priced.valueMilestone(for: poundQuote)?.label(in: .gbp) == "£100",
               "club badge uses a milestone earned in the displayed currency")
        expect(priced.tier(for: .apiValue, quote: wonQuote) == .black
            && priced.tier(for: .apiValue, quote: poundQuote) == .white
            && priced.tier(for: .tokens, quote: wonQuote) == priced.tier(for: .tokens)
            && priced.shareText(metric: .apiValue, quote: poundQuote).contains("White card"),
               "converted card and caption use the same currency-based color")
        let kronaQuote = CurrencyQuote(currency: .sek, usdRate: 10.5, locale: Locale(identifier: "sv_SE"))
        expect(priced.shareText(metric: .apiValue, quote: kronaQuote).contains("13 440,63 kr")
            && priced.tier(for: .apiValue, quote: kronaQuote) == .black,
               "SEK from the cost currency PR also uses Swedish suffix formatting and the correct card club")
        let belowPoundMilestone = CurrencyQuote(currency: .gbp, usdRate: 0.05)
        expect(priced.valueMilestone(for: belowPoundMilestone) == nil
            && priced.valueChallenge(for: belowPoundMilestone) == "What does yours look like?"
            && priced.shareText(metric: .apiValue, quote: belowPoundMilestone).contains("What does yours look like?")
            && !priced.shareText(metric: .apiValue, quote: belowPoundMilestone).contains("Can you top this?"),
               "USD milestone cannot unlock a challenge below the displayed-currency milestone")
        let smallDollars = WeeklyUsageSnapshot.make(buckets: [.codex: [DailyTokenBucket(
            dayStart: now, tokens: 1_000, billableTokens: 1_000, dollars: 1, unpricedTokens: 0
        )]], now: now, calendar: calendar)
        expect(smallDollars.valueMilestone == nil && smallDollars.valueMilestone(for: wonQuote) != nil
            && smallDollars.valueChallenge(for: wonQuote) == "Can you top this?"
            && smallDollars.shareText(metric: .apiValue, quote: wonQuote).contains("Can you top this?"),
               "displayed-currency milestone unlocks the matching challenge even below the USD milestone")
        for wonAmount in [10_715_984.0, 17_028_122.0] {
            expect(WeeklyValueMilestone.earned(amount: wonAmount)?.label(in: .krw) == "₩10M"
                && WeeklyCardTier.earned(usdDollars: wonAmount / wonQuote.usdRate, quote: wonQuote) == .blue,
                   "same won club keeps the same color across the old USD threshold")
        }
        let differentWonRate = CurrencyQuote(currency: .krw, usdRate: 4_000)
        expect(WeeklyCardTier.earned(usdDollars: 10_715_984 / differentWonRate.usdRate,
                                     quote: differentWonRate) == .blue,
               "a rate change cannot recolor the same displayed club")
        expect(WeeklyCardTier.earned(usdDollars: 9_999_999 / wonQuote.usdRate, quote: wonQuote) == .black
            && WeeklyCardTier.earned(usdDollars: 10_000_000 / wonQuote.usdRate, quote: wonQuote) == .blue,
               "converted color changes at the displayed club boundary")
        var partialBuckets = pricedBuckets
        partialBuckets[.grok] = [DailyTokenBucket(dayStart: date("2026-09-06 00:00"), tokens: 500, billableTokens: 500,
                                                 dollars: 0, unpricedTokens: 500)]
        let partial = WeeklyUsageSnapshot.make(buckets: partialBuckets, now: now, calendar: calendar)
        expect(partial.hasPartialPricing && partial.valueSuffix == "+" && partial.hasPricedUsage,
               "unpriced models produce an explicit lower-bound estimate")
        let unread = WeeklyUsageSnapshot.make(buckets: pricedBuckets, now: now, calendar: calendar, hasPartialRecords: true)
        expect(!unread.hasPartialPricing && unread.valueSuffix == "+" && priced.valueSuffix.isEmpty,
               "records that could not be read mark the value as a lower bound too")
        expect(partial.valueMilestone?.label == "$1K", "unpriced tokens cannot inflate the earned milestone")
        expect(partial.tier(for: .apiValue) == .black && summary.tier(for: .apiValue) == .white,
               "unpriced tokens and legacy caches cannot inflate the money color tier")
        expect(partial.shareText(metric: .apiValue).contains("$1,280.06+")
            && partial.shareText(metric: .apiValue).contains("not a bill"),
               "money caption preserves both partial-pricing and estimate qualifiers")
        for invalid in [Double.nan, Double.infinity, -1] {
            let bad = WeeklyUsageSnapshot.make(buckets: [.grok: [DailyTokenBucket(dayStart: date("2026-09-06 00:00"), tokens: 2, billableTokens: 2,
                                                                                 dollars: invalid)]], now: now, calendar: calendar)
            expect(!bad.hasPricedUsage && bad.hasPartialPricing, "invalid prices cannot create a money card")
        }
        let free = WeeklyUsageSnapshot.make(buckets: [.grok: [DailyTokenBucket(dayStart: date("2026-09-06 00:00"), tokens: 2, billableTokens: 2,
                                                                              dollars: 0, unpricedTokens: 0)]], now: now, calendar: calendar)
        expect(free.hasPricedUsage && !free.hasPartialPricing, "known free usage stays distinct from missing pricing")
        expect(WeeklyUsageSnapshot.money(1234.56) == "$1,234.56", "grouped USD amount retains cents")
        expect(WeeklyUsageSnapshot.money(999.9999) == "$999.99", "display does not round up into an unearned milestone")
        expect(WeeklyUsageSnapshot.money(1294.9099999999) == "$1,294.91", "ordinary sums retain cent rounding despite floating-point noise")
        expect(WeeklyUsageSnapshot.money(0.0001) == "<$0.01", "subcent activity never looks free")
        let roundTrip = try JSONDecoder().decode(DailyTokenBucket.self,
                                                 from: JSONEncoder().encode(pricedBuckets[.claude]?[0]))
        expect(roundTrip.dollars == 1000.25 && roundTrip.unpricedTokens == 0, "daily API pricing survives cache round trip")
        expect(abs(cost.dailyTokens.compactMap(\.dollars).reduce(0, +) - Pricing.cost(for: event)) < 0.000001,
               "weekly history uses the same token-category pricing as the cost screen")
        let unknown = TokenEvent(provider: .codex, timestamp: now, model: "unknown-test-model-no-rates",
                                 inputTokens: 10, outputTokens: 2, cacheCreationTokens: 3, cacheReadTokens: 5)
        let unknownCost = CostSummary.summarize(events: [unknown], now: now)
        expect(unknownCost.dailyTokens.compactMap(\.unpricedTokens).reduce(0, +) == 20,
               "unpriced daily history retains cache tokens in coverage accounting")
        let recoveredBucket = DailyTokenBucket(dayStart: date("2026-01-09 00:00"), tokens: 1000, billableTokens: 100,
                                               dollars: 0, unpricedTokens: 1000, recoveredTokens: 1000)
        let recoveredCard = WeeklyUsageSnapshot.make(buckets: [.claude: [recoveredBucket]], period: .thisYear,
                                                      now: now, calendar: calendar)
        expect(recoveredCard.hasRecoveredHistory && recoveredCard.recoveredTokens == 1000,
               "the selected period exposes recovered daily history")
        expect(recoveredCard.hasPartialPricing && !recoveredCard.hasPricedUsage,
               "recovered totals without a model never create a fabricated API price")
        expect(recoveredCard.shareText().contains("Includes recovered daily totals on their original dates."),
               "shared captions explain recovered dates")
        let excludedRecovery = WeeklyUsageSnapshot.make(buckets: [.claude: [recoveredBucket]], included: [.codex],
                                                         period: .thisYear, now: now, calendar: calendar)
        expect(!excludedRecovery.hasRecoveredHistory, "excluded providers do not show a recovery note")
        let recoveryRoundTrip = try JSONDecoder().decode(DailyTokenBucket.self, from: JSONEncoder().encode(recoveredBucket))
        expect(recoveryRoundTrip.recoveredTokens == 1000, "recovery attribution survives the display cache")
        testLastYear(calendar: calendar, date: date, bucket: bucket)
        testLaunchGate()
        testRecapGate(calendar: calendar, date: date)
        print("PASS: \(assertions) weekly-card assertions")
    }

    static func testLastYear(calendar: Calendar, date: (String) -> Date, bucket: (String, Int) -> DailyTokenBucket) {
        let newYear = date("2027-01-01 00:00")
        let interval = WeeklyCardPeriod.lastYear.interval(now: newYear, calendar: calendar)
        expect(interval.start == date("2026-01-01 00:00") && interval.end == newYear,
               "last year is the complete previous calendar year from its first midnight")
        expect(WeeklyCardPeriod.lastYear.interval(now: date("2027-12-31 23:59"), calendar: calendar) == interval,
               "last year stays fixed until the next New Year")
        expect(WeeklyCardPeriod.lastYear.needsExtendedHistory(now: newYear, calendar: calendar),
               "last year reads beyond the year-to-date history kept in memory")
        let card = WeeklyUsageSnapshot.make(buckets: [
            .claude: [bucket("2025-12-31 00:00", 1), bucket("2026-01-01 00:00", 200), bucket("2026-07-04 00:00", 300)],
            .codex: [bucket("2026-12-31 00:00", 400), bucket("2027-01-01 00:00", 1000)]
        ], period: .lastYear, now: date("2027-01-01 13:00"), calendar: calendar)
        expect(card.days.count == 365 && card.totalTokens == 900 && card.activeDays == 3,
               "last year keeps both boundary days and excludes the years around it")
        expect(card.dateLabel == "Jan 1 – Dec 31, 2026", "last year ends on December 31, not today")
        expect(card.tokenHeadline == "My 2026 with AI." && card.valueQualifier == "In 2026.",
               "the card names the year it covers")
        expect(card.shareText().contains("My 2026 with AI: 900 tokens. 3 active days out of 365."),
               "captions name the year they cover")
        expect(WeeklyValueMilestone.earned(dollars: 100_000)?.headline(for: .lastYear) == "Six-figure year.",
               "last year earns yearly milestone headlines")
        let leap = WeeklyUsageSnapshot.make(buckets: [:], period: .lastYear, now: date("2025-06-01 12:00"), calendar: calendar)
        expect(leap.days.count == 366, "a leap year keeps all 366 days")
        expect(card.months.map(\.count) == [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31] && leap.months[1].count == 29
            && card.months.flatMap { Array($0) } == Array(card.days.indices)
            && card.months.map { card.days[$0].reduce(0) { $0 + $1.total } } == [200, 0, 0, 0, 0, 0, 300, 0, 0, 0, 0, 400],
               "every day of the year belongs to its month")

        let monthly = card.monthlyTotals
        expect(monthly.map(\.usage.activeDays).reduce(0, +) == card.activeDays
            && monthly.reduce(0) { $0 + $1.usage.tokens } == card.totalTokens
            && monthly.reduce(0) { $0 + $1.usage.dollars } == card.totalDollars,
               "the monthly readings add up to the annual card")
        expect(monthly.map(\.toDate.tokens) == [200, 200, 200, 200, 200, 200, 500, 500, 500, 500, 500, 900]
            && monthly[11].toDate.activeDays == card.activeDays && monthly[11].toDate.dollars == card.totalDollars,
               "the recap carries the running total across quiet months and lands on the card's totals")
        let mixed = WeeklyUsageSnapshot.make(buckets: [
            .claude: [DailyTokenBucket(dayStart: date("2026-01-31 00:00"), tokens: 40, billableTokens: 40, dollars: 2, unpricedTokens: 10),
                      DailyTokenBucket(dayStart: date("2026-02-01 00:00"), tokens: 12, billableTokens: 12, dollars: nil, unpricedTokens: 0)],
            .codex: [DailyTokenBucket(dayStart: date("2026-01-31 00:00"), tokens: 100, billableTokens: 100, dollars: 9, unpricedTokens: 0)]
        ], period: .lastYear, now: newYear, calendar: calendar).monthlyTotals
        let january = mixed[0].usage
        expect(january.activeDays == 1 && january.amount(for: .tokens) == 140 && january.amount(for: .apiValue) == 11
            && january.unpricedTokens == 10, "shared days count once, with money and tokens kept separate")
        expect(mixed[1].usage.unpricedTokens == 12 && mixed[1].usage.activeDays == 1 && mixed[2].usage.unpricedTokens == 0
            && mixed[2].usage.activeDays == 0, "a month with unpriced usage is distinct from an empty month")
        expect(mixed.prefix(3).map(\.tokenRange) == [0...140, 140...152, 152...152],
               "running tokens include unpriced usage and hold steady through empty months")
        expect(mixed[0].tokensByProvider == [.claude: 40, .codex: 100] && mixed[1].tokensByProvider == [.claude: 12]
            && mixed[2].tokensByProvider.isEmpty, "monthly colors include unpriced tokens and only that month's providers")
        let march = mixed[2].toDate
        expect(march.activeDays == 2 && march.tokens == 152 && march.unpricedTokens == 22 && march.dollars == 11,
               "unpriced tokens carry forward without adding to API value")
        expect(card.showsContributions && !WeeklyUsageSnapshot.make(buckets: [:], now: newYear, calendar: calendar).showsContributions,
               "only the full-year card has a contribution chart")
        expect(card.contributionCell(at: 0) == (0, 4) && card.contributionCell(at: 3) == (1, 0)
            && card.contributionCell(at: 364) == (52, 4),
               "2026 starts on a Thursday and spans 53 Sunday-first weeks")
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        let mondayCard = WeeklyUsageSnapshot.make(buckets: [:], period: .lastYear, now: newYear, calendar: mondayFirst)
        expect(mondayCard.contributionCell(at: 0) == (0, 3) && mondayCard.contributionCell(at: 4) == (1, 0),
               "contribution rows follow the calendar's first weekday")
        let widest = WeeklyUsageSnapshot.make(buckets: [:], period: .lastYear, now: date("2029-01-01 12:00"), calendar: calendar)
        expect(widest.contributionCell(at: 365) == (53, 0), "a leap year starting on Saturday needs 54 weeks")
        let shared = WeeklyUsageSnapshot.make(buckets: [
            .claude: [bucket("2026-03-01 00:00", 10), bucket("2026-03-02 00:00", 30)],
            .codex: [bucket("2026-03-01 00:00", 20), bucket("2026-03-02 00:00", 30)]
        ], period: .lastYear, now: newYear, calendar: calendar)
        expect(shared.days[59].leadingProvider == .codex && shared.days[60].leadingProvider == .claude,
               "a day takes its busiest provider's color, with a stable choice on ties")
        expect(shared.days[0].leadingProvider == nil, "a day without usage has no provider color")
    }

    static func testRecapGate(calendar: Calendar, date: (String) -> Date) {
        let suite = "WeeklyCardRecapTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Could not create test preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let gate = WeeklyCardLaunchGate(defaults: defaults)
        func recapYear(_ now: String) -> Int? { gate.recapYear(now: date(now), calendar: calendar) }
        expect(recapYear("2026-12-31 23:59") == nil, "a year is not recapped before it ends")
        expect(recapYear("2027-01-01 00:00") == 2026 && recapYear("2027-01-31 23:59") == 2026,
               "updates throughout January offer last year's card")
        expect(recapYear("2027-02-01 00:00") == nil && recapYear("2027-10-01 12:00") == nil,
               "updates after January open the weekly card")
        expect(!gate.prepare(version: "0.4.4", existingInstallation: false), "a fresh install skips the invitation")
        expect(gate.prepare(version: "0.5.0", existingInstallation: true)
               && recapYear("2027-02-01 00:00") == 2026 && recapYear("2027-12-31 23:59") == 2026,
               "upgrading to 0.5.0 offers 2026 even after January")
        expect(recapYear("2028-02-01 00:00") == nil, "the release invitation does not carry into another year")
        gate.cardOpened(version: "0.5.0", now: date("2027-03-01 12:00"), calendar: calendar)
        expect(gate.isPending(version: "0.5.0"), "opening the studio during the scan keeps the recap invitation pending")
        gate.complete(version: "0.5.0")
        gate.completeRecap(year: 2026)
        expect(!gate.prepare(version: "0.5.0", existingInstallation: true), "a visible invitation consumes the upgrade")
        expect(gate.prepare(version: "0.5.1", existingInstallation: true)
               && recapYear("2027-10-01 12:00") == nil, "later upgrades return to the weekly card")
        gate.cardOpened(version: "0.5.1", now: date("2027-10-01 12:00"), calendar: calendar)
        expect(!gate.isPending(version: "0.5.1"), "opening the studio still cancels a duplicate weekly prompt")
        expect(recapYear("2027-01-15 12:00") == nil, "later January updates do not repeat the same year")
        expect(recapYear("2028-01-01 00:00") == 2027, "the next year gets its own recap")
        for identifier in [Calendar.Identifier.buddhist, .chinese, .japanese, .islamicUmmAlQura] {
            var other = Calendar(identifier: identifier)
            other.timeZone = calendar.timeZone
            expect(gate.recapYear(now: date("2028-01-15 12:00"), calendar: other) == 2027
                   && gate.recapYear(now: date("2027-01-15 12:00"), calendar: other) == nil
                   && gate.recapYear(now: date("2028-02-20 12:00"), calendar: other) == nil,
                   "\(identifier): the recap year does not depend on the system calendar")
            let recap = WeeklyUsageSnapshot.make(buckets: [:], period: .lastYear, now: date("2027-01-15 12:00"), calendar: other)
            expect(recap.interval == DateInterval(start: date("2026-01-01 00:00"), end: date("2027-01-01 00:00"))
                   && recap.tokenHeadline == "My 2026 with AI.", "\(identifier): last year is January to December, \(recap.interval)")
        }
    }

    static func testLaunchGate() {
        let suite = "WeeklyCardLaunchTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Could not create test preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let gate = WeeklyCardLaunchGate(defaults: defaults)
        expect(!gate.prepare(version: "", existingInstallation: true), "missing build version never triggers a prompt")
        expect(!gate.prepare(version: "0.2.4", existingInstallation: false), "fresh installs establish a baseline without an update prompt")
        expect(!gate.prepare(version: "0.2.4", existingInstallation: true), "normal restart does not reopen the card")
        expect(gate.prepare(version: "0.2.5", existingInstallation: true), "upgrades queue a card presentation")
        let relaunched = WeeklyCardLaunchGate(defaults: defaults)
        expect(relaunched.prepare(version: "0.2.5", existingInstallation: true), "pending presentation survives exit before usage loads")
        relaunched.complete(version: "0.2.5")
        expect(!gate.prepare(version: "0.2.5", existingInstallation: true), "completed presentation remains dismissed after relaunch")
        expect(!gate.prepare(version: "0.2.3", existingInstallation: true), "downgrade does not count as an update")
        expect(!gate.prepare(version: "0.2.5", existingInstallation: true), "returning from a downgrade does not repeat a seen version")
        expect(gate.prepare(version: "0.2.10", existingInstallation: true), "component-wise version comparison handles multi-digit updates")
        gate.complete(version: "0.2.4")
        expect(gate.isPending(version: "0.2.10"), "completing another version cannot consume the current prompt")
        defaults.removePersistentDomain(forName: suite)
        expect(gate.prepare(version: "0.2.5", existingInstallation: true), "existing users without version tracking receive the feature introduction")
        gate.complete(version: "0.2.5")
        expect(!gate.prepare(version: "0.2.5", existingInstallation: true), "legacy migration introduction is also shown only once")
    }
}
