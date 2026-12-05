import Darwin
import Foundation
import IOKit
import Metal

struct Capacity: Sendable {
    let used: UInt64
    let total: UInt64

    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
    var available: UInt64 { total >= used ? total - used : 0 }
}

struct MemoryReading: Sendable {
    let usage: Capacity
    let wired: UInt64
    let compressed: UInt64
    let cached: UInt64
}

struct ByteCounters: Sendable {
    let incoming: UInt64
    let outgoing: UInt64
}

struct TransferReading: Sendable {
    let incoming: Double?
    let outgoing: Double?
    let totals: ByteCounters
}

struct GPUReading: Sendable {
    let activity: Double
    let renderer: Double?
    let tiler: Double?
}

struct Reading: Sendable {
    let cpu: Double?
    let cores: [Double?]
    let memory: MemoryReading?
    let swap: Capacity?
    let disk: TransferReading?
    let diskCapacity: Capacity?
    let network: TransferReading?
    let gpu: GPUReading?
    let processWatts: Double?
    let battery: BatteryReading?
    let sleepBlockers: Set<Int32>?
    let uptime: TimeInterval
    let processes: Int?
}

struct MacDetails {
    let cpu = systemString("machdep.cpu.brand_string")
    let gpu = MTLCreateSystemDefaultDevice()?.name
    let logicalCores = ProcessInfo.processInfo.activeProcessorCount
    let physicalCores = systemUInt32("hw.physicalcpu").map(Int.init)
    let memory = ProcessInfo.processInfo.physicalMemory
}

actor SystemSampler {
    private let host = mach_host_self()
    private var previousCPU: [CPUTicks] = []
    private var previousDisk: [UInt64: ByteCounters]?
    private var previousNetwork: [UInt32: ByteCounters]?
    private var previousTime: TimeInterval?
    private var processSampler = ProcessSampler()
    private var gpuProcessSampler = GPUProcessSampler()
    private var capacity: Capacity?
    private var battery: BatteryReading?
    private var sleepBlockers: Set<Int32>?
    private var metadataTime: TimeInterval?

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    func read() -> (reading: Reading, processes: ProcessReadings, gpuProcessLoads: [ProcessLoad]?) {
        let time = ProcessInfo.processInfo.systemUptime
        let elapsed = previousTime.map { time - $0 }
        let currentCPU = cpuTicks(host)
        let cpu = cpuUtilization(previousCPU, currentCPU)
        let logicalCores = currentCPU.isEmpty ? ProcessInfo.processInfo.activeProcessorCount : currentCPU.count
        let processLoads = processSampler.read(logicalCores: logicalCores)
        let disks = diskCounters()
        let network = networkCounters()
        let diskSpeed = transfer(previousDisk, disks, elapsed: elapsed)
        let netSpeed = transfer(previousNetwork, network, elapsed: elapsed)
        let gpuProcessLoads = gpuProcessSampler.read()

        if metadataTime.map({ time - $0 >= 5 }) ?? true {
            capacity = diskSpace()
            battery = readBattery()
            sleepBlockers = readSleepBlockers()
            metadataTime = time
        }

        previousTime = time
        previousCPU = currentCPU
        previousDisk = disks
        previousNetwork = network

        let reading = Reading(
            cpu: cpu.total, cores: cpu.cores, memory: memoryReading(host), swap: swapUsage(),
            disk: diskSpeed, diskCapacity: capacity, network: netSpeed, gpu: gpuReading(),
            processWatts: processLoads.energy.map { $0.reduce(0) { $0 + $1.watts } },
            battery: battery, sleepBlockers: sleepBlockers,
            uptime: time, processes: processSampler.count
        )
        return (reading, processLoads, gpuProcessLoads)
    }
}

private struct CPUTicks {
    let user: UInt32
    let system: UInt32
    let nice: UInt32
    let idle: UInt32

    func interval(since previous: Self) -> (busy: UInt64, total: UInt64) {
        let busy = UInt64(user &- previous.user) + UInt64(system &- previous.system)
            + UInt64(nice &- previous.nice)
        return (busy, busy + UInt64(idle &- previous.idle))
    }
}

private func cpuTicks(_ host: host_t) -> [CPUTicks] {
    var processors: natural_t = 0
    var raw: processor_info_array_t?
    var itemCount: mach_msg_type_number_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processors, &raw, &itemCount)
        == KERN_SUCCESS, let raw else { return [] }
    defer {
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: raw)),
                      vm_size_t(itemCount) * vm_size_t(MemoryLayout<integer_t>.stride))
    }
    let width = Int(CPU_STATE_MAX)
    guard Int(itemCount) >= Int(processors) * width else { return [] }
    return (0..<Int(processors)).map { index in
        let offset = index * width
        return CPUTicks(
            user: UInt32(bitPattern: raw[offset + Int(CPU_STATE_USER)]),
            system: UInt32(bitPattern: raw[offset + Int(CPU_STATE_SYSTEM)]),
            nice: UInt32(bitPattern: raw[offset + Int(CPU_STATE_NICE)]),
            idle: UInt32(bitPattern: raw[offset + Int(CPU_STATE_IDLE)])
        )
    }
}

private func cpuUtilization(_ previous: [CPUTicks], _ current: [CPUTicks])
    -> (total: Double?, cores: [Double?]) {
    guard previous.count == current.count, !current.isEmpty else {
        return (nil, Array(repeating: nil, count: current.count))
    }
    let intervals = zip(previous, current).map { old, new in new.interval(since: old) }
    let busy = intervals.reduce(UInt64(0)) { $0 + $1.busy }
    let all = intervals.reduce(UInt64(0)) { $0 + $1.total }
    let cores = intervals.map { interval -> Double? in
        interval.total == 0 ? nil : Double(interval.busy) / Double(interval.total)
    }
    return (all == 0 ? nil : Double(busy) / Double(all), cores)
}

private func memoryReading(_ host: host_t) -> MemoryReading? {
    var stats = vm_statistics64_data_t()
    var count = mach_msg_type_number_t(
        MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
    )
    let capacity = Int(count)
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
            host_statistics64(host, HOST_VM_INFO64, $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return nil }
    var pageSize: vm_size_t = 0
    guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }
    let page = UInt64(pageSize)
    let wired = UInt64(stats.wire_count) * page
    let compressed = UInt64(stats.compressor_page_count) * page
    let cached = UInt64(stats.external_page_count) * page
    let resident = (UInt64(stats.active_count) + UInt64(stats.inactive_count)) * page
    let reclaimable = cached + UInt64(stats.purgeable_count) * page
    let physical = ProcessInfo.processInfo.physicalMemory
    let reported = resident + wired + compressed
    let used = min(physical, reported > reclaimable ? reported - reclaimable : 0)
    return MemoryReading(usage: Capacity(used: used, total: physical),
                         wired: wired, compressed: compressed, cached: cached)
}

private func swapUsage() -> Capacity? {
    var usage = xsw_usage()
    var size = MemoryLayout<xsw_usage>.size
    guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
    return Capacity(used: min(usage.xsu_used, usage.xsu_total), total: usage.xsu_total)
}

private func diskSpace() -> Capacity? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    guard let values = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
          let total = values.volumeTotalCapacity, let available = values.volumeAvailableCapacity,
          total > 0 else { return nil }
    return Capacity(used: UInt64(max(0, total - available)), total: UInt64(total))
}

private func registryStats<Value>(
    matching type: String, key: String, read: (io_service_t, [String: Any]) -> Value?
) -> [Value]? {
    guard let match = IOServiceMatching(type) else { return nil }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS else {
        return nil
    }
    defer { IOObjectRelease(iterator) }
    var output: [Value] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        if let statistics = IORegistryEntryCreateCFProperty(service, key as CFString,
                                                            kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any],
           let value = read(service, statistics) {
            output.append(value)
        }
    }
    return output
}

private func diskCounters() -> [UInt64: ByteCounters]? {
    let devices: [(UInt64, ByteCounters)]? = registryStats(matching: "IOBlockStorageDriver", key: "Statistics") {
        service, stats in
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
              let read = stats["Bytes (Read)"] as? NSNumber,
              let written = stats["Bytes (Write)"] as? NSNumber else { return nil }
        return (id, ByteCounters(incoming: read.uint64Value, outgoing: written.uint64Value))
    }
    guard let devices, !devices.isEmpty else { return nil }
    return Dictionary(devices, uniquingKeysWith: { first, _ in first })
}

private func gpuReading() -> GPUReading? {
    let devices: [GPUReading]? = registryStats(matching: "IOAccelerator", key: "PerformanceStatistics") {
        _, stats in
        func percentage(_ key: String) -> Double? {
            guard let value = (stats[key] as? NSNumber)?.doubleValue,
                  (0...100).contains(value) else { return nil }
            return value / 100
        }
        guard let activity = percentage("Device Utilization %") ?? percentage("GPU Activity(%)") else {
            return nil
        }
        return GPUReading(activity: activity, renderer: percentage("Renderer Utilization %"),
                          tiler: percentage("Tiler Utilization %"))
    }
    return devices?.max { $0.activity < $1.activity }
}

private func networkCounters() -> [UInt32: ByteCounters]? {
    var selector: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    let selectorCount = UInt32(selector.count)
    var size = 0
    guard sysctl(&selector, selectorCount, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    return buffer.withUnsafeMutableBytes { bytes in
        guard sysctl(&selector, selectorCount, bytes.baseAddress, &size, nil, 0) == 0 else { return nil }
        var counters: [UInt32: ByteCounters] = [:]
        var offset = 0
        while offset + 4 <= size {
            let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4, offset + length <= size else { break }
            if bytes[offset + 3] == UInt8(RTM_IFINFO2), length >= MemoryLayout<if_msghdr2>.size {
                let info = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let index = UInt32(info.ifm_index)
                var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                if if_indextoname(index, &name) != nil {
                    let interface = String(decoding: name.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)),
                                           as: UTF8.self)
                    // Physical Ethernet and Wi-Fi adapters avoid counting VPN and bridge traffic twice.
                    if interface.hasPrefix("en"), interface.dropFirst(2).first?.isNumber == true {
                        counters[index] = ByteCounters(incoming: info.ifm_data.ifi_ibytes,
                                                       outgoing: info.ifm_data.ifi_obytes)
                    }
                }
            }
            offset += length
        }
        return counters.isEmpty ? nil : counters
    }
}

private func transfer<ID: Hashable>(
    _ previous: [ID: ByteCounters]?, _ current: [ID: ByteCounters]?, elapsed: TimeInterval?
) -> TransferReading? {
    guard let current else { return nil }
    let totals = current.values.reduce(into: (incoming: UInt64(0), outgoing: UInt64(0))) {
        $0.incoming += $1.incoming
        $0.outgoing += $1.outgoing
    }
    let totalCounters = ByteCounters(incoming: totals.incoming, outgoing: totals.outgoing)
    guard let previous, let elapsed, elapsed > 0, elapsed < 5 else {
        return TransferReading(incoming: nil, outgoing: nil, totals: totalCounters)
    }
    var incoming = 0.0
    var outgoing = 0.0
    for (id, counters) in current {
        guard let old = previous[id] else { continue }
        if counters.incoming >= old.incoming { incoming += Double(counters.incoming - old.incoming) }
        if counters.outgoing >= old.outgoing { outgoing += Double(counters.outgoing - old.outgoing) }
    }
    return TransferReading(incoming: incoming / elapsed, outgoing: outgoing / elapsed, totals: totalCounters)
}

private func systemUInt32(_ name: String) -> UInt32? {
    var value: UInt32 = 0
    var size = MemoryLayout<UInt32>.size
    return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
}

private func systemString(_ name: String) -> String? {
    var length = 0
    guard sysctlbyname(name, nil, &length, nil, 0) == 0, length > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: length)
    guard sysctlbyname(name, &buffer, &length, nil, 0) == 0 else { return nil }
    return String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
}
