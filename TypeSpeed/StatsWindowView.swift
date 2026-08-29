import SwiftUI
import Charts

struct StatsWindowView: View {
    @EnvironmentObject var engine: MetricsEngine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if engine.permission.isBlocking {
                    PermissionCard()
                        .padding(16)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                } else if engine.permission == .stalled {
                    StalledBanner()
                }

                recordsSection
                lifetimeSection
                todaySection
                historySection
            }
            .padding(24)
        }
        .navigationTitle("TypeSpeed")
        .frame(minWidth: 640, minHeight: 520)
    }

    // MARK: All-time records

    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("All-Time Records")
            HStack(spacing: 14) {
                BigStat(
                    title: "Best minute",
                    value: Fmt.wpm(engine.record.bestMinuteWPM),
                    unit: "WPM",
                    caption: Fmt.date(engine.record.bestMinuteDate),
                    systemImage: "bolt.fill"
                )
                BigStat(
                    title: "Best day average",
                    value: Fmt.wpm(engine.record.bestDayAverageWPM),
                    unit: "WPM",
                    caption: Fmt.day(engine.record.bestDayAverageDay),
                    systemImage: "calendar"
                )
            }
        }
    }

    // MARK: Lifetime totals

    private var lifetimeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Lifetime")
            HStack(spacing: 14) {
                SmallStat(title: "Words typed", value: Fmt.int(engine.record.lifetimeWords))
                SmallStat(title: "Keystrokes", value: Fmt.int(engine.record.lifetimeCharacters + engine.record.lifetimeWordBreaks + engine.record.lifetimeDeletes))
                SmallStat(title: "Active time", value: Fmt.duration(seconds: engine.record.lifetimeActiveSeconds))
                SmallStat(title: "Tracking since", value: Fmt.day(engine.record.firstSeen.map { DayKey.string(for: $0) }))
            }
        }
    }

    // MARK: Today

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Today")
            HStack(spacing: 14) {
                SmallStat(title: "Average WPM", value: Fmt.wpm(engine.today.averageWPM))
                SmallStat(title: "Peak WPM", value: Fmt.wpm(engine.today.peakWPM))
                SmallStat(title: "Words", value: Fmt.int(engine.today.words))
                SmallStat(title: "Active time", value: Fmt.duration(seconds: engine.today.activeSeconds))
                SmallStat(title: "Clean", value: Fmt.percent(engine.today.accuracy))
            }
        }
    }

    // MARK: History

    private var recentDays: [DailyStat] {
        Array(engine.days.suffix(30))
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Daily History")

            if recentDays.isEmpty {
                Text("No history yet. Come back after a day of typing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Chart(recentDays) { day in
                    BarMark(
                        x: .value("Day", day.day),
                        y: .value("Avg WPM", day.averageWPM)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                }
                .chartXAxis {
                    AxisMarks { _ in AxisTick(); AxisGridLine() }
                }
                .frame(height: 160)

                DailyTable(days: recentDays.reversed())
            }
        }
    }
}

// MARK: - Building blocks

struct SectionHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.title3.weight(.semibold))
    }
}

struct BigStat: View {
    let title: String
    let value: String
    let unit: String
    let caption: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct SmallStat: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct DailyTable: View {
    let days: [DailyStat]

    var body: some View {
        Table(days) {
            TableColumn("Date") { Text(Fmt.day($0.day)) }
            TableColumn("Avg WPM") { Text(Fmt.wpm($0.averageWPM)).monospacedDigit() }
            TableColumn("Peak WPM") { Text(Fmt.wpm($0.peakWPM)).monospacedDigit() }
            TableColumn("Words") { Text(Fmt.int($0.words)).monospacedDigit() }
            TableColumn("Active") { Text(Fmt.duration(seconds: $0.activeSeconds)) }
            TableColumn("Clean") { Text(Fmt.percent($0.accuracy)).monospacedDigit() }
        }
        .frame(minHeight: 220)
    }
}
