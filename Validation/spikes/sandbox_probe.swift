import Foundation
import IOKit.ps
import Network

// Runs under App Sandbox with NO network entitlement. Local connect to 127.0.0.1:9 is used
// only to see whether sandbox denies sockets (EPERM) or the kernel refuses (ECONNREFUSED).
print("sandbox container: \(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] ?? "not sandboxed")")
let token = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled], reason: "NOVA sandbox spike")
print("SANDBOX activity begun")
Thread.sleep(forTimeInterval: 4)
ProcessInfo.processInfo.endActivity(token)
print("SANDBOX activity ended")

let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
print("SANDBOX IOPS providing=\((blob.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeRetainedValue() }) as String? ?? "nil")")

let fd = socket(AF_INET, SOCK_STREAM, 0)
var addr = sockaddr_in()
addr.sin_family = sa_family_t(AF_INET)
addr.sin_port = in_port_t(9).bigEndian
addr.sin_addr.s_addr = inet_addr("127.0.0.1")
let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
print("SANDBOX connect rc=\(rc) errno=\(errno) (\(String(cString: strerror(errno))))")
close(fd)
