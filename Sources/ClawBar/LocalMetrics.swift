import Foundation

struct LocalMetrics {
    let processorCount: Int
    let memoryTotalBytes: UInt64
    let diskAvailableBytes: Int64?
    let uptimeSeconds: TimeInterval

    static func read() -> LocalMetrics {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let available = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return LocalMetrics(
            processorCount: ProcessInfo.processInfo.activeProcessorCount,
            memoryTotalBytes: ProcessInfo.processInfo.physicalMemory,
            diskAvailableBytes: available?.volumeAvailableCapacityForImportantUsage,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime
        )
    }

    var compactDescription: String {
        let ram = ByteCountFormatter.string(fromByteCount: Int64(memoryTotalBytes), countStyle: .memory)
        let disk = diskAvailableBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "?"
        let hours = Int(uptimeSeconds / 3600)
        let uptime = hours >= 24 ? "\(hours / 24)d \(hours % 24)h" : "\(hours)h \((Int(uptimeSeconds) / 60) % 60)m"
        return "Mac \(processorCount)c · RAM \(ram) · disk free \(disk) · up \(uptime)"
    }
}
