import Foundation

// Spike 1: compile-check ProcessInfo activity APIs under Swift 6 language mode.
let info = ProcessInfo.processInfo
let token = info.beginActivity(options: [.idleSystemSleepDisabled], reason: "NOVA spike compile check")
info.endActivity(token)
print("compiled and ran OK, token type: \(type(of: token))")
