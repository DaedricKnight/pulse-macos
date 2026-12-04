import Foundation
import IOKit

struct GPUProcessSampler {
    private struct QueueTime {
        let api: String?
        let nanoseconds: UInt64
    }

    private struct Client {
        let pid: Int32
        let name: String
        let times: [QueueTime]

        func timeSince(_ old: Self) -> Double? {
            guard pid == old.pid, times.count == old.times.count else { return nil }
            var delta = 0.0
            for (current, previous) in zip(times, old.times) {
                guard current.api == previous.api, current.nanoseconds >= previous.nanoseconds else {
                    return nil
                }
                delta += Double(current.nanoseconds - previous.nanoseconds)
            }
            return delta
        }
    }

    private struct Sample {
        let time: TimeInterval
        let clients: [UInt64: Client]
    }

    private var previous: Sample?

    mutating func read() -> [ProcessLoad]? {
        let current = Sample(time: ProcessInfo.processInfo.systemUptime, clients: Self.readClients())
        defer { previous = current }
        guard let previous else { return nil }
        let elapsed = current.time - previous.time
        guard elapsed > 0, elapsed <= 2.5 else { return nil }

        // Compare clients by registry ID so opening or closing a queue doesn't add old GPU time.
        var loads: [Int32: ProcessLoad] = [:]
        var hasMeasurement = false
        for (id, client) in current.clients {
            guard let old = previous.clients[id], let delta = client.timeSince(old) else { continue }
            hasMeasurement = true
            guard delta > 0 else { continue }
            let fraction = (loads[client.pid]?.fraction ?? 0) + delta / (elapsed * 1_000_000_000)
            loads[client.pid] = ProcessLoad(pid: client.pid, name: client.name, fraction: fraction)
        }
        return hasMeasurement ? loads.values.sorted(by: ProcessLoad.byLoad) : nil
    }

    private static func readClients() -> [UInt64: Client] {
        var accelerators: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &accelerators
        ) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(accelerators) }

        var counters: [UInt64: Client] = [:]
        while case let accelerator = IOIteratorNext(accelerators), accelerator != 0 {
            defer { IOObjectRelease(accelerator) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &clients)
                    == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(clients) }
            while case let service = IOIteratorNext(clients), service != 0 {
                defer { IOObjectRelease(service) }
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                      let client = readClient(service) else { continue }
                counters[id] = client
            }
        }
        return counters
    }

    private static func readClient(_ service: io_registry_entry_t) -> Client? {
        var raw: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &raw, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = raw?.takeRetainedValue() as? [String: Any],
              let owner = properties["IOUserClientCreator"] as? String,
              owner.hasPrefix("pid ") else { return nil }

        let parts = owner.dropFirst(4).split(separator: ",", maxSplits: 1)
        guard let first = parts.first, let pid = Int32(first), pid > 0 else { return nil }
        let name = parts.dropFirst().first?.trimmingCharacters(in: .whitespaces)

        let times: [QueueTime]
        if let total = properties["accumulatedGPUTime"] as? UInt64 {
            times = [QueueTime(api: nil, nanoseconds: total)]
        } else if let usage = properties["AppUsage"] as? [[String: Any]] {
            times = usage.compactMap { row in
                guard let api = row["API"] as? String,
                      let time = row["accumulatedGPUTime"] as? UInt64 else { return nil }
                return QueueTime(api: api, nanoseconds: time)
            }
            guard times.count == usage.count else { return nil }
        } else {
            return nil
        }
        guard !times.isEmpty else { return nil }
        return Client(pid: pid, name: name ?? "", times: times)
    }
}
