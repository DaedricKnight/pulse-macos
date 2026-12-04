import SwiftUI

struct EnergyPage: View {
    @ObservedObject var model: MonitorModel
    let theme: MonitorTheme
    let language: MonitorLanguage
    @ViewState private var query = ""
    @ViewState private var ranking = Ranking.now

    private enum Ranking {
        case now, session
    }

    private var accent: Color { theme.networkOut }
    private var battery: BatteryReading? { model.current?.battery }

    private var rows: [ProcessEnergy] {
        let all = model.processes.energy ?? []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = term.isEmpty ? all : all.filter {
            language.processName($0.name, pid: $0.pid).localizedCaseInsensitiveContains(term)
                || String($0.pid).contains(term)
        }
        guard ranking == .session else { return filtered }
        return filtered.sorted {
            $0.milliwattHours == $1.milliwattHours ? $0.pid < $1.pid : $0.milliwattHours > $1.milliwattHours
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(language.text(.energy))
                        .font(.system(size: 34, weight: .semibold))
                        .tracking(-0.9)
                        .accessibilityAddTraits(.isHeader)
                    Text(language.text(.energyDescription))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").accessibilityHidden(true)
                    TextField(language.text(.processSearch), text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityLabel(language.text(.processSearchHelp))
                }
                .font(.system(size: 12))
                .foregroundStyle(theme.secondary)
                .padding(9)
                .frame(width: 223)
                .background(theme.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border) }
            }
            processTable
            HStack(spacing: 12) {
                let power = model.trace(accent) { $0.processWatts }
                let ceiling = max(1, (power.values.compactMap { $0 }.max() ?? 0).rounded(.up))
                energyCard(language.text(.processPower), value: language.watts(model.current?.processWatts)) {
                    chart(power, ceiling: ceiling, period: language.text(.minuteAxis),
                          context: "\(language.text(.cpuUtilization)) \(language.percent(model.current?.cpu))")
                }
                .help(language.text(.totalProcessPowerHelp))
                energyCard(language.text(.battery), value: language.percent(battery?.charge)) {
                    batteryStatus
                }
                energyCard(language.text(.chargeHistory), value: language.text(.twelveHours)) {
                    chart(PlotTrace(values: model.batteryTrace, color: theme.disk), ceiling: 1, period: language.text(.twelveHourAxis))
                }
            }
        }
        .padding(23)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var processTable: some View {
        let loads = rows
        let gpu = Dictionary(uniqueKeysWithValues: (model.gpuProcessLoads ?? []).map { ($0.pid, $0.fraction) })
        let blockers = model.current?.sleepBlockers
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(language.text(.processName)).frame(maxWidth: .infinity, alignment: .leading)
                Text("PID").frame(width: 54, alignment: .trailing)
                sortButton(language.text(.cpuWatts), .now, width: 87)
                    .help(language.text(.currentWattsHelp))
                sortButton(language.text(.sessionEnergy), .session, width: 122)
                    .help(language.text(.sessionEnergyHelp))
                Text(language.text(.gpu)).frame(width: 71, alignment: .trailing)
                    .help(language.text(.gpuEnergyHelp))
                Text(language.text(.preventsSleep)).frame(width: 97, alignment: .trailing)
                    .help(language.text(.preventsSleepHelp))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(theme.rail)
            Rectangle().fill(theme.border).frame(height: 1)

            if loads.isEmpty {
                let message: MonitorText = model.processes.energy == nil
                    ? (model.readings.count < 2 ? .samplingEnergy : .energyUnavailable)
                    : .noMatchingProcesses
                Text(language.text(message))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(loads) { load in
                            energyRow(load, gpu: gpu[load.pid], blocksSleep: blockers.map { $0.contains(load.pid) })
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border).allowsHitTesting(false)
        }
    }

    private func sortButton(_ title: String, _ option: Ranking, width: CGFloat) -> some View {
        Button {
            ranking = option
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if ranking == option { Image(systemName: "chevron.down").accessibilityHidden(true) }
            }
            .frame(width: width, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(ranking == option ? .isSelected : [])
    }

    private func energyRow(_ load: ProcessEnergy, gpu: Double?, blocksSleep: Bool?) -> some View {
        let name = language.processName(load.name, pid: load.pid)
        return HStack(spacing: 14) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .help(name)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(String(load.pid), width: 54)
            value(language.decimal(load.watts, digits: 3), width: 87, color: accent)
            value(language.decimal(load.milliwattHours, digits: 2), width: 122)
            value(language.percent(gpu), width: 71)
            value(blocksSleep.map { language.text($0 ? .yes : .no) } ?? "—", width: 97,
                  color: blocksSleep == true ? accent : nil)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.border.opacity(0.65)).frame(height: 1).padding(.leading, 12)
        }
        .accessibilityElement(children: .combine)
    }

    private func value(_ text: String, width: CGFloat, color: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 11, weight: color != nil ? .semibold : .regular, design: .monospaced))
            .foregroundStyle(color ?? theme.secondary)
            .frame(width: width, alignment: .trailing)
    }

    private func energyCard<Content: View>(_ title: String, value: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(value).font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondary)
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border) }
    }

    private func chart(_ trace: PlotTrace, ceiling: Double, period: String, context: String? = nil) -> some View {
        VStack(spacing: 4) {
            HistoryChart(traces: [trace], ceiling: ceiling, theme: theme, compact: true)
                .frame(height: 58)
            HStack {
                Text(period)
                Spacer()
                if let context {
                    Text(context)
                    Spacer()
                }
                Text(language.text(.now))
            }
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(theme.secondary)
        }
    }

    private var batteryStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let battery {
                ProgressView(value: battery.charge)
                    .tint(theme.disk)
                    .accessibilityLabel(language.text(.batteryCharge))
                Label(battery.onAC ? language.text(.onAdapter) : language.text(.onBattery),
                      systemImage: battery.onAC ? "powerplug" : "battery.50percent")
                    .font(.system(size: 12, weight: .medium))
                Text(batteryTime(battery))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            } else {
                Text(language.text(.noBattery))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 73, alignment: .topLeading)
    }

    private func batteryTime(_ reading: BatteryReading) -> String {
        if reading.onAC && reading.charged { return language.text(.batteryCharged) }
        if reading.onAC && !reading.charging { return language.text(.notCharging) }
        guard let minutes = reading.remainingMinutes else { return language.text(.estimatingTime) }
        let time = minutes < 60
            ? language.text(.minutesValue, String(minutes))
            : language.text(.hoursMinutes, String(minutes / 60), String(minutes % 60))
        return language.text(reading.onAC ? .timeToFull : .timeRemaining, time)
    }
}
