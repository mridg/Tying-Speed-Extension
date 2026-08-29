import SwiftUI
import Charts

struct MenuBarView: View {
    @EnvironmentObject var engine: MetricsEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if engine.permission.isBlocking {
                PermissionCard()
            } else {
                if engine.permission == .stalled {
                    StalledBanner()
                }
                header
                Divider()
                HourChart(samples: engine.lastHour,
                          average: engine.lastHourAverageWPM)
                    .frame(height: 150)
                Divider()
                quickStats
            }

            Divider()
            HStack {
                Button("Open Stats Window") {
                    openWindow(id: WindowID.main)
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .font(.callout)
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Fmt.wpm(engine.liveWPM))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("WPM")
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("now").font(.caption2).foregroundStyle(.tertiary)
                Text("last 60 seconds").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var quickStats: some View {
        HStack(spacing: 0) {
            stat("Peak / hr", Fmt.wpm(engine.lastHourPeakWPM))
            Divider().frame(height: 30)
            stat("Avg / hr", Fmt.wpm(engine.lastHourAverageWPM))
            Divider().frame(height: 30)
            stat("Words today", Fmt.int(engine.today.words))
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Line chart of the last 60 minutes of WPM.
struct HourChart: View {
    let samples: [MinuteSample]
    let average: Double

    private var hasData: Bool { samples.contains { $0.characters > 0 } }

    var body: some View {
        Group {
            if hasData {
                Chart {
                    ForEach(samples) { sample in
                        AreaMark(
                            x: .value("Time", sample.date),
                            y: .value("WPM", sample.wpm)
                        )
                        .foregroundStyle(
                            .linearGradient(
                                colors: [.accentColor.opacity(0.35), .accentColor.opacity(0.02)],
                                startPoint: .top, endPoint: .bottom)
                        )
                        .interpolationMethod(.monotone)

                        LineMark(
                            x: .value("Time", sample.date),
                            y: .value("WPM", sample.wpm)
                        )
                        .foregroundStyle(Color.accentColor)
                        .interpolationMethod(.monotone)
                    }
                    if average > 0 {
                        RuleMark(y: .value("Average", average))
                            .foregroundStyle(.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("avg \(Fmt.wpm(average))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .minute, count: 15)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour().minute())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("Start typing — your last hour will show up here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct PermissionCard: View {
    @EnvironmentObject var engine: MetricsEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Input Monitoring needed", systemImage: "lock.shield")
                .font(.headline)
            Text("""
                 TypeSpeed counts keystroke timing to calculate your WPM. It never \
                 records which keys you press.
                 """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 3) {
                stepLabel(1, "Open System Settings → Privacy & Security → Input Monitoring")
                stepLabel(2, "Turn TypeSpeed on (add it with + if it isn't listed)")
                stepLabel(3, "Click “Recheck”. If still stuck, click “Quit & Reopen”.")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            HStack {
                Button("Open Settings") { engine.openInputMonitoringSettings() }
                Button("Recheck") { engine.evaluateHealth() }
                Button("Quit & Reopen") { engine.relaunchApp() }
            }
            .font(.callout)

            Text("""
                 Dev builds are ad-hoc signed, so macOS may show a stale entry after \
                 a rebuild — remove TypeSpeed from the list, then add it again.
                 """)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stepLabel(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(n).").monospacedDigit()
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StalledBanner: View {
    @EnvironmentObject var engine: MetricsEngine

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Permission granted, but no keystrokes are coming through.")
                    .font(.caption)
                Text("A relaunch usually fixes this.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Reopen") { engine.relaunchApp() }
                .font(.caption)
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
