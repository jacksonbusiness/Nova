import AppKit
import IOKit.ps
import NOVACore

/// Forwards system wake and application termination to the main actor.
///
/// Owners must call `stop()` before releasing the observer. Registrations are removed explicitly,
/// because the notification center does not release them automatically.
@MainActor
public final class SystemLifecycleObserver {
    private var registrations: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private let onWake: @MainActor () -> Void
    private let onWillTerminate: @MainActor () -> Void
    private let onClockOrTimeZoneChange: @MainActor () -> Void

    public init(
        onWake: @escaping @MainActor () -> Void,
        onWillTerminate: @escaping @MainActor () -> Void,
        onClockOrTimeZoneChange: @escaping @MainActor () -> Void = {}
    ) {
        self.onWake = onWake
        self.onWillTerminate = onWillTerminate
        self.onClockOrTimeZoneChange = onClockOrTimeZoneChange
    }

    public var isObserving: Bool { !registrations.isEmpty }

    public func start() {
        guard registrations.isEmpty else { return }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let wakeToken = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onWake() }
        }
        registrations.append((workspaceCenter, wakeToken))

        let terminateToken = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onWillTerminate() }
        }
        registrations.append((NotificationCenter.default, terminateToken))

        // Manual clock changes and time-zone changes change which schedule windows are active.
        for name in [NSNotification.Name.NSSystemClockDidChange, NSNotification.Name.NSSystemTimeZoneDidChange] {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onClockOrTimeZoneChange() }
            }
            registrations.append((NotificationCenter.default, token))
        }
    }

    public func stop() {
        for registration in registrations {
            registration.center.removeObserver(registration.token)
        }
        registrations.removeAll()
    }
}

/// Forwards power-source changes (AC ↔ battery, and charge changes) to the main actor, using the
/// public IOKit power-source run-loop notification.
///
/// The callback is not guaranteed to fire for every change, so the controller also re-checks on a
/// heartbeat. Call `stop()` before releasing the observer. The run-loop source holds an unretained
/// pointer to this object.
@MainActor
public final class PowerSourceObserver {
    private var source: CFRunLoopSource?
    private let onChange: @MainActor () -> Void

    public init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    public var isRunning: Bool { source != nil }

    public func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let observer = Unmanaged<PowerSourceObserver>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in observer.onChange() }
        }
        guard let created = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else {
            return
        }
        source = created
        CFRunLoopAddSource(CFRunLoopGetMain(), created, .defaultMode)
    }

    public func stop() {
        guard let existing = source else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), existing, .defaultMode)
        source = nil
    }
}
