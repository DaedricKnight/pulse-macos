import Darwin
import Foundation

protocol MeasuredProcess: Identifiable where ID == Int32 {
    var pid: Int32 { get }
    var name: String { get }
}

extension MeasuredProcess {
    var id: Int32 { pid }
}

struct ProcessLoad: MeasuredProcess, Sendable {
    let pid: Int32
    let name: String
    let fraction: Double

    static func byLoad(_ left: Self, _ right: Self) -> Bool {
        left.fraction == right.fraction ? left.pid < right.pid : left.fraction > right.fraction
    }
}

struct ProcessMemory: MeasuredProcess, Sendable {
    let pid: Int32
    let name: String
    let bytes: UInt64
}

struct ProcessTransfer: MeasuredProcess, Sendable {
    let pid: Int32
    let name: String
    let incoming: Double
    let outgoing: Double

    static func byThroughput(_ left: Self, _ right: Self) -> Bool {
        let leftRate = left.incoming + left.outgoing
        let rightRate = right.incoming + right.outgoing
        return leftRate == rightRate ? left.pid < right.pid : leftRate > rightRate
    }
}

struct ProcessReadings: Sendable {
    var cpu: [ProcessLoad]?
    var memory: [ProcessMemory]?
    var disk: [ProcessTransfer]?
    var energy: [ProcessEnergy]?
}

struct ProcessSampler {
    private struct Counter {
        let startedSeconds: UInt64
        let startedMicroseconds: UInt64
        let cpuTicks: UInt64
        let sampledAt: UInt64
        let name: String
        let disk: ByteCounters?
        let energy: UInt64?
        let observedEnergy: Double
    }

    private var previous: [Int32: Counter] = [:]
    private var previousTime: TimeInterval?
    private(set) var count: Int?

    mutating func read(logicalCores: Int) -> ProcessReadings {
        guard let pids = runningPIDs() else {
            previous.removeAll()
            previousTime = nil
            count = nil
            return ProcessReadings()
        }
        count = pids.count
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = previousTime.map { now - $0 } ?? 0
        let cores = Double(max(1, logicalCores))

        var current: [Int32: Counter] = [:]
        var loads: [ProcessLoad] = []
        var memory: [ProcessMemory] = []
        var diskLoads: [ProcessTransfer] = []
        var energyLoads: [ProcessEnergy] = []
        var hasDiskBaseline = false
        var hasEnergyBaseline = false
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        for pid in pids {
            var info = proc_taskallinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size else { continue }
            // Task time and the sampling clock are both in Mach absolute time units.
            let sampledAt = mach_absolute_time()
            let sameProcess = previous[pid].flatMap { old in
                old.startedSeconds == info.pbsd.pbi_start_tvsec
                    && old.startedMicroseconds == info.pbsd.pbi_start_tvusec ? old : nil
            }
            let name = sameProcess?.name ?? processName(info.pbsd)
            let cpuTicks = info.ptinfo.pti_total_user + info.ptinfo.pti_total_system
            let resources = resourceUsage(pid)
            let disk = resources.map {
                ByteCounters(incoming: $0.ri_diskio_bytesread, outgoing: $0.ri_diskio_byteswritten)
            }
            let energy = resources?.ri_energy_nj
            var observedEnergy = sameProcess?.observedEnergy ?? 0
            if let energy, let old = sameProcess?.energy, elapsed > 0, elapsed <= 2.5,
               energy > 0, energy >= old {
                hasEnergyBaseline = true
                let delta = Double(energy - old)
                observedEnergy += delta
                energyLoads.append(ProcessEnergy(pid: pid, name: name, watts: delta / elapsed / 1e9,
                                                 milliwattHours: observedEnergy / 3.6e9))
            }
            current[pid] = Counter(startedSeconds: info.pbsd.pbi_start_tvsec,
                                   startedMicroseconds: info.pbsd.pbi_start_tvusec,
                                   cpuTicks: cpuTicks, sampledAt: sampledAt, name: name, disk: disk,
                                   energy: energy, observedEnergy: observedEnergy)
            if let resources, resources.ri_phys_footprint > 0 {
                memory.append(ProcessMemory(pid: pid, name: name, bytes: resources.ri_phys_footprint))
            }
            if let disk, let old = sameProcess?.disk, elapsed > 0, elapsed <= 2.5,
               disk.incoming >= old.incoming, disk.outgoing >= old.outgoing {
                hasDiskBaseline = true
                let read = Double(disk.incoming - old.incoming) / elapsed
                let written = Double(disk.outgoing - old.outgoing) / elapsed
                if read > 0 || written > 0 {
                    diskLoads.append(ProcessTransfer(pid: pid, name: name, incoming: read, outgoing: written))
                }
            }
            guard let old = sameProcess, sampledAt > old.sampledAt, cpuTicks >= old.cpuTicks else { continue }
            let availableTicks = Double(sampledAt - old.sampledAt) * cores
            let usage = Double(cpuTicks - old.cpuTicks) / availableTicks
            if usage > 0 {
                loads.append(ProcessLoad(pid: pid, name: name, fraction: usage))
            }
        }
        let hasBaseline = !previous.isEmpty
        previous = current
        previousTime = now
        return ProcessReadings(
            cpu: hasBaseline && !current.isEmpty ? loads.sorted(by: ProcessLoad.byLoad) : nil,
            memory: memory.isEmpty ? nil : memory.sorted {
                $0.bytes == $1.bytes ? $0.pid < $1.pid : $0.bytes > $1.bytes
            },
            disk: hasDiskBaseline ? diskLoads.sorted(by: ProcessTransfer.byThroughput) : nil,
            energy: hasEnergyBaseline ? energyLoads.sorted {
                $0.watts == $1.watts ? $0.pid < $1.pid : $0.watts > $1.watts
            } : nil
        )
    }

    private func resourceUsage(_ pid: Int32) -> rusage_info_v6? {
        var resources = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &resources) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        return result == 0 ? resources : nil
    }

    private func runningPIDs() -> [Int32]? {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return nil }
        var pids = [Int32](repeating: 0, count: Int(expected) + 64)
        let found = pids.withUnsafeMutableBytes { raw in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard found > 0 else { return nil }
        return pids.prefix(Int(found)).filter { $0 > 0 }
    }

    private func processName(_ info: proc_bsdinfo) -> String {
        let registered = withUnsafeBytes(of: info.pbi_name) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        if !registered.isEmpty { return registered }
        return withUnsafeBytes(of: info.pbi_comm) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}
