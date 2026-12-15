import Foundation
import Darwin
import SystemConfiguration
import IOKit
import IOKit.pwr_mgt

extension Watchdog {
    final class SystemEventMonitor {
        private static let msgCanSystemSleep: UInt32 = 0xe0000270
        private static let msgSystemWillSleep: UInt32 = 0xe0000280
        private static let msgSystemHasPoweredOn: UInt32 = 0xe0000300

        private let lock = NSLock()
        private let sem = DispatchSemaphore(value: 0)
        private var signaled = false
        private var wakePending = false
        private var netPending = false
        private var rootPort: io_connect_t = 0
        private var notifyPort: IONotificationPortRef?
        private var notifier: io_object_t = 0
        private var scStore: SCDynamicStore?
        private var runLoop: CFRunLoop?
        private var stopped = false

        func start() {
            let thread = Thread { [weak self] in
                guard let self = self else { return }
                let rl = CFRunLoopGetCurrent()
                self.lock.lock()
                if self.stopped {
                    self.lock.unlock()
                    return
                }
                self.runLoop = rl
                self.lock.unlock()

                let selfPtr = Unmanaged.passUnretained(self).toOpaque()

                var ctx = SCDynamicStoreContext(version: 0, info: selfPtr, retain: nil, release: nil, copyDescription: nil)
                let netCb: SCDynamicStoreCallBack = { _, _, info in
                    guard let info = info else { return }
                    let mon = Unmanaged<SystemEventMonitor>.fromOpaque(info).takeUnretainedValue()
                    mon.notifyNetworkChanged()
                }
                if let store = SCDynamicStoreCreate(nil, "com.chroxy.app.watchdog.net" as CFString, netCb, &ctx) {
                    let keys: [CFString] = ["State:/Network/Global/IPv4" as CFString]
                    let patterns: [CFString] = ["State:/Network/Interface/en.*/Link" as CFString]
                    if SCDynamicStoreSetNotificationKeys(store, keys as CFArray, patterns as CFArray),
                        let src = SCDynamicStoreCreateRunLoopSource(nil, store, 0)
                    {
                        CFRunLoopAddSource(rl, src, .defaultMode)
                        self.lock.lock()
                        self.scStore = store
                        self.lock.unlock()
                    }
                }

                var nPort: IONotificationPortRef?
                var nObj: io_object_t = 0
                let powerCb: IOServiceInterestCallback = { refcon, _, msgType, msgArg in
                    guard let refcon = refcon else { return }
                    let mon = Unmanaged<SystemEventMonitor>.fromOpaque(refcon).takeUnretainedValue()
                    switch msgType {
                    case SystemEventMonitor.msgCanSystemSleep, SystemEventMonitor.msgSystemWillSleep:
                        let rp = mon.currentRootPort()
                        if rp != 0 {
                            IOAllowPowerChange(rp, Int(bitPattern: msgArg))
                        }
                    case SystemEventMonitor.msgSystemHasPoweredOn:
                        mon.notifySystemWoke()
                    default:
                        break
                    }
                }
                let rp = IORegisterForSystemPower(selfPtr, &nPort, powerCb, &nObj)
                if rp != 0, let np = nPort {
                    self.lock.lock()
                    self.rootPort = rp
                    self.notifyPort = np
                    self.notifier = nObj
                    self.lock.unlock()
                    CFRunLoopAddSource(rl, IONotificationPortGetRunLoopSource(np).takeUnretainedValue(), .defaultMode)
                }

                CFRunLoopRun()
            }
            thread.name = "Chroxy-SystemEventMonitor"
            thread.start()
        }

        private func currentRootPort() -> io_connect_t {
            lock.lock()
            defer { lock.unlock() }
            return rootPort
        }

        private func notifySystemWoke() {
            lock.lock()
            wakePending = true
            let shouldSignal = !signaled
            if shouldSignal { signaled = true }
            lock.unlock()
            if shouldSignal { sem.signal() }
        }

        private func notifyNetworkChanged() {
            lock.lock()
            netPending = true
            let shouldSignal = !signaled
            if shouldSignal { signaled = true }
            lock.unlock()
            if shouldSignal { sem.signal() }
        }

        func signalExit() {
            lock.lock()
            let shouldSignal = !signaled
            if shouldSignal { signaled = true }
            lock.unlock()
            if shouldSignal { sem.signal() }
        }

        func consumeEvents() -> (woke: Bool, netChanged: Bool) {
            lock.lock()
            let w = wakePending
            let n = netPending
            wakePending = false
            netPending = false
            lock.unlock()
            return (w, n)
        }

        func wait(seconds: TimeInterval) {
            _ = sem.wait(timeout: .now() + seconds)
            lock.lock()
            signaled = false
            lock.unlock()
        }

        func stop() {
            lock.lock()
            stopped = true
            let rl = runLoop
            let np = notifyPort
            var nObj = notifier
            let rp = rootPort
            runLoop = nil
            notifyPort = nil
            notifier = 0
            rootPort = 0
            scStore = nil
            let shouldSignal = !signaled
            if shouldSignal { signaled = true }
            lock.unlock()

            if shouldSignal { sem.signal() }
            if let rl = rl { CFRunLoopStop(rl) }
            if nObj != 0 { IODeregisterForSystemPower(&nObj) }
            if let np = np { IONotificationPortDestroy(np) }
            if rp != 0 { IOServiceClose(rp) }
        }
    }
}
