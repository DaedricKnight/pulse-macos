import Foundation
import IOKit.ps
import IOKit.pwr_mgt

struct ProcessEnergy: MeasuredProcess, Sendable {
    let pid: Int32
    let name: String
    let watts: Double
    let milliwattHours: Double
}

struct BatteryReading: Sendable {
    let charge: Double
    let onAC: Bool
    let charging: Bool
    let charged: Bool
    let remainingMinutes: Int?
}

func readBattery() -> BatteryReading? {
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
        return nil
    }
    for source in sources {
        guard let values = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
              values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = values[kIOPSCurrentCapacityKey] as? Double,
              let maximum = values[kIOPSMaxCapacityKey] as? Double, maximum > 0 else { continue }
        let onAC = values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutes = values[onAC ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
        return BatteryReading(charge: min(max(current / maximum, 0), 1), onAC: onAC,
                              charging: values[kIOPSIsChargingKey] as? Bool == true,
                              charged: values[kIOPSIsChargedKey] as? Bool == true,
                              remainingMinutes: minutes.flatMap { $0 >= 0 ? $0 : nil })
    }
    return nil
}

func readSleepBlockers() -> Set<Int32>? {
    var dictionary: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&dictionary) == kIOReturnSuccess,
          let assertions = dictionary?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else {
        return nil
    }
    let blocking = ["NoIdleSleepAssertion", "PreventUserIdleSystemSleep", "PreventSystemSleep"]
    return Set(assertions.compactMap { pid, entries in
        entries.contains { entry in
            (entry["AssertLevel"] as? Int ?? 0) > 0
                && blocking.contains(entry["AssertType"] as? String ?? "")
        } ? pid.int32Value : nil
    })
}

struct BatteryHistory {
    private struct Point: Codable {
        let time: Date
        let charge: Double
    }

    private static let key = "batteryHistory"
    private static let duration: TimeInterval = 12 * 60 * 60
    private var points: [Point] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Point].self, from: data) {
            points = saved
        }
    }

    mutating func record(_ charge: Double, at time: Date = Date()) -> Bool {
        if let last = points.last, (0..<60).contains(time.timeIntervalSince(last.time)) {
            return false
        }
        points.removeAll { $0.time < time.addingTimeInterval(-Self.duration) || $0.time > time }
        points.append(Point(time: time, charge: charge))
        if let data = try? JSONEncoder().encode(points) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
        return true
    }

    func trace(at time: Date = Date()) -> [Double?] {
        var values = [Double?](repeating: nil, count: 61)
        for point in points {
            let age = time.timeIntervalSince(point.time)
            guard (0...Self.duration).contains(age) else { continue }
            values[60 - Int(age / (Self.duration / 60))] = point.charge
        }
        return values
    }
}
