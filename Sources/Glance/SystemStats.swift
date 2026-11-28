import Darwin
import Foundation

struct CPUUsage {
    let user: Double   // 0...1
    let system: Double // 0...1
    var total: Double { user + system }
}

struct MemoryUsage {
    let total: UInt64
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    var used: UInt64 { app + wired + compressed }
    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

enum MemoryPressure: String {
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"
}

/// Reads CPU and memory stats straight from the Mach kernel APIs.
/// No subprocesses, no polling of `top`, no allocations per sample beyond a few structs.
final class SystemStats {
    private let host = mach_host_self()
    private let pageSize: UInt64
    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?

    let physicalMemory = ProcessInfo.processInfo.physicalMemory

    init() {
        var size: vm_size_t = 0
        host_page_size(host, &size)
        pageSize = UInt64(size)
        _ = cpu() // prime the first delta
    }

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    /// CPU usage since the previous call. Returns nil on the very first call.
    func cpu() -> CPUUsage? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        // cpu_ticks is (user, system, idle, nice)
        let now = (user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
        defer { lastTicks = now }
        guard let prev = lastTicks else { return nil }

        // UInt32 counters can wrap; wrapping subtraction handles it.
        let user = Double(now.user &- prev.user) + Double(now.nice &- prev.nice)
        let system = Double(now.system &- prev.system)
        let idle = Double(now.idle &- prev.idle)
        let total = user + system + idle
        guard total > 0 else { return CPUUsage(user: 0, system: 0) }
        return CPUUsage(user: user / total, system: system / total)
    }

    /// Memory usage computed the same way Activity Monitor's "Memory Used" is:
    /// app memory + wired + compressed.
    func memory() -> MemoryUsage? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        let internalPages = UInt64(vm.internal_page_count)
        let purgeable = UInt64(vm.purgeable_count)
        let app = (internalPages > purgeable ? internalPages - purgeable : 0) * pageSize
        return MemoryUsage(
            total: physicalMemory,
            app: app,
            wired: UInt64(vm.wire_count) * pageSize,
            compressed: UInt64(vm.compressor_page_count) * pageSize
        )
    }

    func pressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        switch level {
        case 4: return .critical
        case 2: return .warning
        default: return .normal
        }
    }

    /// Swap currently in use, in bytes.
    func swapUsed() -> UInt64 {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return 0 }
        return swap.xsu_used
    }
}
