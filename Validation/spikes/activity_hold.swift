import Foundation

// Spike 2/3 helper. Usage: activity_hold <mode> [holdSeconds]
//  mode "end":   begin activity, hold, endActivity, exit normally
//  mode "exit":  begin activity, hold, exit without endActivity
//  mode "crash": begin activity, hold, then trap (fatalError) without endActivity
//  mode "hang":  begin activity, hold (used for kill -9 / SIGTERM tests)
//  mode "systemonly": like "hang" but requests only the system-sleep assertion
let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "end"
let hold = args.count > 2 ? Double(args[2]) ?? 8 : 8
let info = ProcessInfo.processInfo
// "systemonly" requests only the system-sleep assertion (the "allow display sleep" mode).
let options: ProcessInfo.ActivityOptions = mode == "systemonly"
    ? [.idleSystemSleepDisabled]
    : [.idleSystemSleepDisabled, .idleDisplaySleepDisabled]
let token = info.beginActivity(options: options, reason: "NOVA spike \(mode)")
print("ACTIVE pid=\(getpid()) mode=\(mode)")
fflush(stdout)
Thread.sleep(forTimeInterval: hold)
switch mode {
case "end":
    info.endActivity(token)
    print("ENDED")
    fflush(stdout)
case "exit":
    print("EXITING without endActivity")
    fflush(stdout)
    exit(0)
case "crash":
    fatalError("NOVA spike deliberate crash")
default:
    print("HOLD_DONE")
    fflush(stdout)
    info.endActivity(token)
}
