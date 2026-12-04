import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct PulseApp: App {
    @StateObject private var model = MonitorModel()
    @AppStorage("monitorLanguage") private var language = MonitorLanguage.russian

    var body: some Scene {
        Window(language.text(.windowTitle), id: "pulse") {
            MonitorWindow(model: model, language: $language)
                .environment(\.locale, language.locale)
                .navigationTitle(language.text(.windowTitle))
                .frame(minWidth: 890, minHeight: 640)
                .task { await model.sampleContinuously() }
        }
        .defaultSize(width: 1130, height: 770)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
    }
}

@MainActor
final class MonitorModel: ObservableObject {
    @Published private(set) var readings: [Reading] = []
    @Published private(set) var processes = ProcessReadings()
    @Published private(set) var gpuProcessLoads: [ProcessLoad]?
    @Published private(set) var networkProcesses = NetworkProcessReading.waiting
    @Published private(set) var batteryTrace: [Double?] = []
    let mac = MacDetails()
    private let sampler = SystemSampler()
    private var batteryHistory = BatteryHistory()

    var current: Reading? { readings.last }

    func sampleContinuously() async {
        let clock = ContinuousClock()
        var next = clock.now
        while !Task.isCancelled {
            let (reading, processReadings, gpuLoads) = await sampler.read()
            if let last = readings.last, reading.uptime - last.uptime > 2.5 {
                readings.removeAll(keepingCapacity: true)
            }
            readings.append(reading)
            if readings.count > 61 { readings.removeFirst(readings.count - 61) }
            processes = processReadings
            gpuProcessLoads = gpuLoads
            if let battery = reading.battery {
                let changed = batteryHistory.record(battery.charge)
                if changed || batteryTrace.isEmpty { batteryTrace = batteryHistory.trace() }
            }
            next = max(next.advanced(by: .seconds(1)), clock.now.advanced(by: .milliseconds(50)))
            do {
                try await clock.sleep(until: next)
            } catch {
                return
            }
        }
    }

    func sampleNetworkProcesses() async {
        networkProcesses = .waiting
        while !Task.isCancelled {
            do {
                let loads = try await readNetworkProcesses()
                try Task.checkCancellation()
                networkProcesses = .measured(loads)
            } catch {
                guard !Task.isCancelled else { return }
                networkProcesses = .unavailable
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func trace(_ color: Color, _ value: (Reading) -> Double?) -> PlotTrace {
        PlotTrace(values: readings.map(value), color: color)
    }
}

private enum UtilizationView: String, CaseIterable {
    case cores, total, processes

    var title: MonitorText {
        switch self {
        case .cores: .allCores
        case .total: .total
        case .processes: .processes
        }
    }

}

private enum MonitorTab: String, CaseIterable, Identifiable {
    case performance, resources, energy, language
    var id: Self { self }
    var index: KeyEquivalent {
        switch self {
        case .performance: "1"
        case .resources: "2"
        case .energy: "3"
        case .language: "4"
        }
    }
    var title: MonitorText {
        switch self {
        case .performance: .performance
        case .resources: .resources
        case .energy: .energy
        case .language: .language
        }
    }
    var icon: String {
        switch self {
        case .performance: "gauge.with.dots.needle.67percent"
        case .resources: "chart.xyaxis.line"
        case .energy: "bolt"
        case .language: "globe"
        }
    }
}

private enum Instrument: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network, gpu
    var id: Self { self }

    var title: MonitorText {
        switch self {
        case .cpu: .processor
        case .memory: .memory
        case .disk: .disks
        case .network: .network
        case .gpu: .graphics
        }
    }

    var icon: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .gpu: "square.3.layers.3d"
        }
    }

    var processHeading: MonitorText {
        switch self {
        case .cpu: .cpuProcesses
        case .memory: .memoryProcesses
        case .disk: .diskProcesses
        case .network: .networkProcesses
        case .gpu: .gpuProcesses
        }
    }

    var dataLabel: MonitorText {
        switch self {
        case .cpu: .cpu
        case .gpu: .gpu
        default: title
        }
    }

    func accent(_ theme: MonitorTheme) -> Color {
        switch self {
        case .cpu: theme.cpu
        case .memory: theme.memory
        case .disk: theme.disk
        case .network: theme.network
        case .gpu: theme.gpu
        }
    }
}

private struct MonitorWindow: View {
    @ObservedObject var model: MonitorModel
    @Binding var language: MonitorLanguage
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var tab = MonitorTab.performance
    @ViewState private var device = Instrument.cpu
    @ViewState private var deviceViews: [Instrument: UtilizationView] = [:]

    private var theme: MonitorTheme { MonitorTheme(dark: colorScheme == .dark) }
    private var reading: Reading? { model.current }
    private var coreCount: Int { max(model.mac.logicalCores, reading?.cores.count ?? 0) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(theme.border).frame(height: 1)
            switch tab {
            case .performance: performance
            case .resources: resources
            case .energy: EnergyPage(model: model, theme: theme, language: language)
            case .language: LanguagePage(language: $language, theme: theme)
            }
        }
        .background(theme.window)
        .foregroundStyle(theme.ink)
    }

    private var toolbar: some View {
        HStack(spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.cpu)
                    .frame(width: 33, height: 33)
                    .background(theme.cpu.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text(language.text(.appName)).font(.system(size: 18, weight: .semibold))
            }
            .frame(width: 157, alignment: .leading)

            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(MonitorTab.allCases) { option in
                    Button { tab = option } label: {
                        Label(language.text(option.title), systemImage: option.icon)
                            .font(.system(size: 12, weight: option == tab ? .semibold : .medium))
                            .foregroundStyle(option == tab ? theme.cpu : theme.secondary)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(option == tab ? theme.panel : .clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(option.index, modifiers: .command)
                    .accessibilityAddTraits(option == tab ? .isSelected : [])
                }
            }
            .padding(3)
            .background(theme.rail, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border)
            }
            Spacer(minLength: 0)

            Label {
                Text(language.text(.samplingInterval))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondary)
            } icon: {
                Circle().fill(theme.disk).frame(width: 6, height: 6)
            }
            .frame(width: 157, alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .padding(.top, 29)
        .padding(.bottom, 14)
    }

    private var performance: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(theme.border).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(language.text(device.title))
                            .font(.system(size: 34, weight: .semibold))
                            .tracking(-0.9)
                            .accessibilityAddTraits(.isHeader)
                        Text(deviceDetail)
                            .font(.system(size: 13))
                            .foregroundStyle(theme.secondary)
                    }
                    HStack(alignment: .top, spacing: 16) {
                        performanceChart
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        deviceMetrics
                            .frame(width: 193)
                    }
                }
                .padding(23)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(language.text(.devices))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .padding(.leading, 7)
                .padding(.bottom, 9)

            ForEach(Instrument.allCases) { item in
                deviceButton(item)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13)
        .padding(.top, 24)
        .frame(width: 207)
        .frame(maxHeight: .infinity)
        .background(theme.rail)
    }

    private func deviceButton(_ item: Instrument) -> some View {
        let overview = overview(for: item)
        let chart = traces(for: item)
        let accent = item.accent(theme)
        return Button {
            device = item
        } label: {
            HStack(spacing: 9) {
                HistoryChart(traces: chart, ceiling: ceiling(for: item, traces: chart),
                             theme: theme, compact: true)
                    .frame(width: 61, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Label(language.text(item.title), systemImage: item.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .labelStyle(.titleOnly)
                    Text(overview)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(device == item ? accent : theme.secondary)
                        .lineLimit(2)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .frame(minHeight: 59)
            .background(device == item ? accent.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(device == item ? accent.opacity(0.38) : .clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(device == item ? .isSelected : [])
    }

    private var performanceChart: some View {
        let selection = deviceViews[device] ?? (device == .cpu ? .cores : .total)
        let heading = switch selection {
        case .cores: language.text(.perCore)
        case .total: chartTitle
        case .processes: language.text(device.processHeading)
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(heading)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                utilizationPicker(selection)
            }
            if selection == .processes {
                deviceProcesses
            } else if selection == .cores {
                let columnCount = coreCount == 1 ? 1 : coreCount <= 4 ? 2 : coreCount <= 8 ? 3 : 4
                let columns = Array(repeating: GridItem(.flexible(minimum: 95), spacing: 10),
                                    count: columnCount)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(0..<coreCount, id: \.self) { core in
                        coreChart(core)
                    }
                }
                HStack {
                    Text(language.text(.minuteAxis))
                    Spacer()
                    Text(language.text(.now))
                }
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondary)
            } else {
                let chart = traces(for: device)
                chartWithAxes(chart, ceiling: ceiling(for: device, traces: chart), height: 315, rate: isRate(device))
            }
        }
    }

    private func utilizationPicker(_ selection: UtilizationView) -> some View {
        let options: [UtilizationView] = device == .cpu ? UtilizationView.allCases : [.total, .processes]
        let accent = device.accent(theme)
        return HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let selected = selection == option
                Button { deviceViews[device] = option } label: {
                    Text(language.text(option.title))
                        .font(.system(size: 10, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? accent : theme.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(selected ? theme.panel : .clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(theme.rail, in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7).strokeBorder(theme.border)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(language.text(.dataView, language.text(device.dataLabel)))
    }

    @ViewBuilder
    private var deviceProcesses: some View {
        switch device {
        case .cpu:
            processTable(model.processes.cpu, columns: [ProcessColumn(language.text(.cpu), 64, sorted: true)],
                         help: language.text(.cpuUsageHelp)) {
                [language.percent($0.fraction, digits: 1)]
            }
        case .gpu:
            processTable(model.gpuProcessLoads, columns: [ProcessColumn(language.text(.gpu), 64, sorted: true)],
                         unavailable: .gpuUnavailable,
                         help: language.text(.gpuUsageHelp)) {
                [language.percent($0.fraction, digits: 1)]
            }
        case .memory:
            processTable(model.processes.memory, columns: [ProcessColumn(language.text(.ram), 90, sorted: true),
                                                          ProcessColumn(language.text(.share), 57)],
                         help: language.text(.memoryUsageHelp)) {
                [language.bytes($0.bytes), language.percent(Double($0.bytes) / Double(model.mac.memory), digits: 1)]
            }
        case .disk:
            processTable(model.processes.disk, columns: [ProcessColumn(language.text(.diskRead), 94), ProcessColumn(language.text(.diskWrite), 94)],
                         help: language.text(.diskSortHelp)) {
                [language.speed($0.incoming), language.speed($0.outgoing)]
            }
        case .network:
            networkProcessTable
                .task { await model.sampleNetworkProcesses() }
        }
    }

    private var networkProcessTable: some View {
        let loads: [ProcessTransfer]?
        let waiting: Bool
        switch model.networkProcesses {
        case .waiting: (loads, waiting) = (nil, true)
        case .measured(let measured): (loads, waiting) = (measured, false)
        case .unavailable: (loads, waiting) = (nil, false)
        }
        return processTable(loads, columns: [ProcessColumn(language.text(.receive), 94), ProcessColumn(language.text(.send), 94)],
                            waiting: waiting, unavailable: .networkUnavailable,
                            help: language.text(.networkSortHelp)) {
            [language.speed($0.incoming), language.speed($0.outgoing)]
        }
    }

    private struct ProcessColumn: Identifiable {
        let title: String
        let width: CGFloat
        let sorted: Bool
        var id: String { title }

        init(_ title: String, _ width: CGFloat, sorted: Bool = false) {
            self.title = title
            self.width = width
            self.sorted = sorted
        }
    }

    private func processTable<Row: MeasuredProcess>(
        _ loads: [Row]?, columns: [ProcessColumn], waiting: Bool? = nil,
        unavailable: MonitorText = .readingsUnavailable, help: String,
        values: @escaping (Row) -> [String]
    ) -> some View {
        let accent = device.accent(theme)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(language.text(.processName))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("PID")
                    .frame(width: 56, alignment: .trailing)
                ForEach(columns) { column in
                    HStack(spacing: 4) {
                        Text(column.title)
                        if column.sorted { Image(systemName: "chevron.down").accessibilityHidden(true) }
                    }
                    .frame(width: column.width, alignment: .trailing)
                    .help(help)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 12)
            .frame(height: 33)
            .background(theme.rail)
            Rectangle().fill(theme.border).frame(height: 1)

            if let loads, !loads.isEmpty {
                LazyVStack(spacing: 0) {
                    ForEach(loads) { load in
                        processRow(load, columns: columns, values: values(load), accent: accent)
                    }
                }
            } else {
                Text(language.text(loads != nil ? .noActiveProcesses :
                                   (waiting ?? (model.readings.count < 2)) ? .samplingProcesses : unavailable))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 82)
            }
        }
        .background(theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border)
                .allowsHitTesting(false)
        }
    }

    private func processRow(_ load: some MeasuredProcess, columns: [ProcessColumn], values: [String],
                            accent: Color) -> some View {
        let name = language.processName(load.name, pid: load.pid)
        return HStack(spacing: 12) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .help(name)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(String(load.pid))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.secondary)
                .frame(width: 56, alignment: .trailing)
            ForEach(columns.indices, id: \.self) { index in
                Text(values[index])
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                    .frame(width: columns[index].width, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.border.opacity(0.7)).frame(height: 1).padding(.leading, 12)
        }
        .accessibilityElement(children: .combine)
    }

    private func coreChart(_ core: Int) -> some View {
        let value = reading.flatMap { core < $0.cores.count ? $0.cores[core] : nil }
        let series = model.trace(theme.cpu) { core < $0.cores.count ? $0.cores[core] : nil }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language.text(.core, String(core + 1)))
                    .foregroundStyle(theme.secondary)
                Spacer(minLength: 2)
                Text(language.percent(value)).monospacedDigit()
            }
            .font(.system(size: 10, weight: .medium))
            HistoryChart(traces: [series], ceiling: 1, theme: theme)
                .frame(height: coreCount <= 4 ? 152 : coreCount <= 12 ? 103 : 77)
        }
        .padding(8)
        .background(theme.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border)
        }
        .accessibilityElement(children: .combine)
    }

    private var deviceMetrics: some View {
        VStack(alignment: .leading, spacing: 0) {
            let summary = metrics(for: device)
            if let current = summary.first {
                VStack(alignment: .leading, spacing: 6) {
                    Text(current.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondary)
                    Text(current.value)
                        .font(.system(size: 27, weight: .semibold, design: .monospaced))
                        .tracking(-1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.66)
                        .foregroundStyle(current.tint ?? device.accent(theme))
                }
                .accessibilityElement(children: .combine)
                .padding(.bottom, 13)
            }
            ForEach(summary.dropFirst()) { row in
                Rectangle().fill(theme.border).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.label)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondary)
                    Text(row.value)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(row.tint ?? theme.ink)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(theme.border)
        }
    }

    private var resources: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .firstTextBaseline) {
                    Text(language.text(.resourceHistory))
                        .font(.system(size: 30, weight: .semibold))
                        .tracking(-0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(language.text(.lastMinute))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondary)
                }
                .padding(.bottom, 2)
                resourceCard(language.text(.processor), icon: Instrument.cpu.icon, device: .cpu, metrics: [
                    Metric(language.text(.utilization), language.percent(reading?.cpu), theme.cpu)
                ])
                resourceCard(language.text(.memoryAndSwap), icon: Instrument.memory.icon, device: .memory, metrics: [
                    Metric(language.text(.ram), usageLabel(reading?.memory?.usage), theme.memory),
                    Metric(language.text(.swap), usageLabel(reading?.swap), theme.swap),
                ])
                resourceCard(language.text(.networkTraffic), icon: Instrument.network.icon, device: .network, metrics: [
                    Metric(language.text(.receive), language.speed(reading?.network?.incoming), theme.network),
                    Metric(language.text(.transmit), language.speed(reading?.network?.outgoing), theme.networkOut),
                    Metric(language.text(.received), language.bytes(reading?.network?.totals.incoming)),
                    Metric(language.text(.sent), language.bytes(reading?.network?.totals.outgoing)),
                ])
            }
            .padding(.horizontal, 29)
            .padding(.vertical, 20)
            .frame(maxWidth: 1250)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resourceCard(_ title: String, icon: String, device: Instrument, metrics: [Metric]) -> some View {
        let chart = traces(for: device)
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            chartWithAxes(chart, ceiling: ceiling(for: device, traces: chart), height: 84, rate: isRate(device))
            HStack(alignment: .top, spacing: 15) {
                ForEach(metrics) { stat in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            if let tint = stat.tint {
                                Circle().fill(tint).frame(width: 6, height: 6)
                            }
                            Text(stat.label)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.secondary)
                        }
                        Text(stat.value)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .frame(minWidth: 115, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(theme.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border)
        }
    }

    private func chartWithAxes(_ traces: [PlotTrace], ceiling: Double, height: CGFloat, rate: Bool)
        -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 7) {
                VStack {
                    Text(rate ? language.speed(ceiling) : language.percent(1))
                    Spacer(minLength: 1)
                    Text(rate ? language.speed(0) : language.percent(0))
                }
                .frame(width: rate ? 70 : 31, height: height, alignment: .trailing)
                HistoryChart(traces: traces, ceiling: ceiling, theme: theme)
                    .frame(height: height)
                    .overlay {
                        if !traces.contains(where: { $0.values.contains(where: { $0 != nil }) }) {
                            Text(model.readings.count < 2 ? language.text(.sampling) : language.text(.noReadings))
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondary)
                        }
                    }
            }
            HStack {
                Text(language.text(.minuteAxis))
                Spacer()
                Text(language.text(.now))
            }
            .padding(.leading, rate ? 77 : 38)
        }
        .font(.system(size: 9, weight: .medium, design: .monospaced))
        .foregroundStyle(theme.secondary)
    }

    private var deviceDetail: String {
        switch device {
        case .cpu: model.mac.cpu ?? language.text(.macProcessor)
        case .memory: language.text(.ramCapacity, language.bytes(model.mac.memory))
        case .disk: language.text(.diskDetails)
        case .network: language.text(.networkDetails)
        case .gpu: model.mac.gpu ?? language.text(.graphicsProcessor)
        }
    }

    private var chartTitle: String {
        switch device {
        case .cpu, .gpu: language.text(.totalUtilization)
        case .memory: language.text(.memoryUsage)
        case .disk: language.text(.readsAndWrites)
        case .network: language.text(.sentAndReceived)
        }
    }

    private func traces(for item: Instrument) -> [PlotTrace] {
        switch item {
        case .cpu: [model.trace(theme.cpu) { $0.cpu }]
        case .memory: [
            model.trace(theme.memory) { $0.memory?.usage.fraction },
            model.trace(theme.swap) { $0.swap?.fraction },
        ]
        case .disk: [
            model.trace(theme.disk) { $0.disk?.incoming },
            model.trace(theme.diskWrite) { $0.disk?.outgoing },
        ]
        case .network: [
            model.trace(theme.network) { $0.network?.incoming },
            model.trace(theme.networkOut) { $0.network?.outgoing },
        ]
        case .gpu: [model.trace(theme.gpu) { $0.gpu?.activity }]
        }
    }

    private func metrics(for item: Instrument) -> [Metric] {
        switch item {
        case .cpu: [
            Metric(language.text(.cpuUtilization), language.percent(reading?.cpu)),
            Metric(language.text(.logicalCores), String(model.mac.logicalCores)),
            Metric(language.text(.physicalCores), model.mac.physicalCores.map(String.init) ?? "—"),
            Metric(language.text(.processCount), reading?.processes?.formatted(.number.locale(language.locale)) ?? "—"),
            Metric(language.text(.uptime), uptimeLabel(reading?.uptime)),
            Metric(language.text(.graphWindow), language.text(.minute)),
        ]
        case .memory: [
            Metric(language.text(.ramUsed), language.percent(reading?.memory?.usage.fraction)),
            Metric(language.text(.used), usageLabel(reading?.memory?.usage)),
            Metric(language.text(.wired), language.bytes(reading?.memory?.wired)),
            Metric(language.text(.compressed), language.bytes(reading?.memory?.compressed)),
            Metric(language.text(.fileCache), language.bytes(reading?.memory?.cached)),
            Metric(language.text(.swap), usageLabel(reading?.swap), theme.swap),
        ]
        case .disk: [
            Metric(language.text(.diskRead), language.speed(reading?.disk?.incoming), theme.disk),
            Metric(language.text(.diskWrite), language.speed(reading?.disk?.outgoing), theme.diskWrite),
            Metric(language.text(.bytesRead), language.bytes(reading?.disk?.totals.incoming)),
            Metric(language.text(.bytesWritten), language.bytes(reading?.disk?.totals.outgoing)),
            Metric(language.text(.volumeFree), language.bytes(reading?.diskCapacity?.available)),
            Metric(language.text(.volumeCapacity), language.bytes(reading?.diskCapacity?.total)),
        ]
        case .network: [
            Metric(language.text(.receive), language.speed(reading?.network?.incoming), theme.network),
            Metric(language.text(.transmit), language.speed(reading?.network?.outgoing), theme.networkOut),
            Metric(language.text(.totalReceived), language.bytes(reading?.network?.totals.incoming)),
            Metric(language.text(.totalSent), language.bytes(reading?.network?.totals.outgoing)),
        ]
        case .gpu: [
            Metric(language.text(.gpuUtilization), language.percent(reading?.gpu?.activity)),
            Metric(language.text(.rendering), language.percent(reading?.gpu?.renderer)),
            Metric(language.text(.tiling), language.percent(reading?.gpu?.tiler)),
        ]
        }
    }

    private func overview(for item: Instrument) -> String {
        switch item {
        case .memory: usageLabel(reading?.memory?.usage)
        case .disk: "↓ \(language.speed(reading?.disk?.incoming))\n↑ \(language.speed(reading?.disk?.outgoing))"
        case .network: "↓ \(language.speed(reading?.network?.incoming))\n↑ \(language.speed(reading?.network?.outgoing))"
        default: metrics(for: item).first?.value ?? "—"
        }
    }

    private func ceiling(for item: Instrument, traces: [PlotTrace]) -> Double {
        isRate(item) ? rateCeiling(traces) : 1
    }

    private func isRate(_ item: Instrument) -> Bool { item == .disk || item == .network }

    private func usageLabel(_ capacity: Capacity?) -> String {
        guard let capacity else { return "—" }
        if capacity.total == 0 { return language.bytes(capacity.used) }
        return "\(language.bytes(capacity.used)) / \(language.bytes(capacity.total))"
    }

    private func uptimeLabel(_ time: TimeInterval?) -> String {
        guard let time else { return "—" }
        let elapsed = Int(time)
        let days = elapsed / 86_400
        let clock = String(format: "%02d:%02d:%02d", elapsed / 3_600 % 24, elapsed / 60 % 60, elapsed % 60)
        return days > 0 ? language.text(.daysAndTime, String(days), clock) : clock
    }
}

private struct Metric: Identifiable {
    let label: String
    let value: String
    let tint: Color?

    var id: String { label }

    init(_ label: String, _ value: String, _ tint: Color? = nil) {
        self.label = label
        self.value = value
        self.tint = tint
    }
}
