import Foundation

enum NetworkProcessReading {
    case waiting
    case measured([ProcessTransfer])
    case unavailable
}

func readNetworkProcesses() async throws -> [ProcessTransfer] {
    let interval = 1
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    process.arguments = ["-n", "-x", "-P", "-L", "2", "-d", "-J", "bytes_in,bytes_out", "-s", String(interval)]
    process.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { _, locale in locale }
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    defer {
        if process.isRunning { process.terminate() }
    }

    return try await withTaskCancellationHandler {
        // The first sample contains totals since the connections opened. The second contains one interval.
        var sample = 0
        var loads: [ProcessTransfer] = []
        for try await line in output.fileHandleForReading.bytes.lines {
            if line == ",bytes_in,bytes_out," {
                sample += 1
            } else if sample == 2, let load = networkProcess(line, interval: Double(interval)) {
                loads.append(load)
            }
        }
        try Task.checkCancellation()
        guard sample == 2 else { throw CocoaError(.fileReadCorruptFile) }
        return loads.sorted(by: ProcessTransfer.byThroughput)
    } onCancel: {
        if process.isRunning { process.terminate() }
    }
}

private func networkProcess(_ line: String, interval: TimeInterval) -> ProcessTransfer? {
    let row = line.hasSuffix(",") ? line.dropLast() : line[...]
    guard let sentSeparator = row.lastIndex(of: ","),
          let receivedSeparator = row[..<sentSeparator].lastIndex(of: ","),
          let received = UInt64(row[row.index(after: receivedSeparator)..<sentSeparator]),
          let sent = UInt64(row[row.index(after: sentSeparator)...]),
          received > 0 || sent > 0 else { return nil }
    let owner = row[..<receivedSeparator].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    guard let period = owner.lastIndex(of: "."),
          let pid = Int32(owner[owner.index(after: period)...]), pid > 0 else { return nil }
    let name = String(owner[..<period]).replacingOccurrences(of: "\"\"", with: "\"")
    return ProcessTransfer(pid: pid, name: name, incoming: Double(received) / interval,
                           outgoing: Double(sent) / interval)
}
