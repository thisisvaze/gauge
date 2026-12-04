import Foundation
import Testing
@testable import Gauge

@Test func `helpers roll up into their app, XPC services into their client, CLI processes stay separate`() {
    let procs = [
        Proc(pid: 1, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", bytes: 100),
        Proc(pid: 2, path: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)", bytes: 300),
        Proc(pid: 3, path: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", bytes: 50),
        Proc(pid: 4, path: "/Applications/Raycast.app/Contents/MacOS/Raycast", bytes: 10),
        Proc(pid: 5, path: "/opt/homebrew/bin/node", bytes: 200),
        Proc(pid: 6, path: "/opt/homebrew/bin/node", bytes: 20),
        Proc(pid: 7, path: "/System/Library/Frameworks/QuickLook.framework/XPCServices/ThumbnailsAgent.xpc/Contents/MacOS/ThumbnailsAgent", bytes: 5),
    ]
    let g = groups(procs, owner: { [3: 4, 7: 999][$0] })  // 999 isn't ours, so 7 stays put
    #expect(g.map(\.name) == ["Google Chrome", "node", "Raycast", "node", "ThumbnailsAgent"])
    #expect(g.map(\.bytes) == [400, 200, 60, 20, 5])
    #expect(g.map(\.owner) == [nil, 5, nil, 6, 7])
}

@Test func `only macOS's own binaries count as system`() {
    #expect(isSystem("/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"))
    #expect(isSystem("/usr/libexec/trustd"))
    #expect(isSystem(""))
    #expect(!isSystem("/usr/local/bin/redis-server"))
    #expect(!isSystem("/opt/homebrew/bin/node"))
    #expect(!isSystem("/Applications/Slack.app/Contents/MacOS/Slack"))
    #expect(isSystem("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/XPCServices/SimulatorTrampoline.xpc/Contents/MacOS/SimulatorTrampoline"))
    #expect(!isSystem("/Library/Developer/CommandLineTools/usr/bin/python3"))
}

@Test func `du output becomes a tree sorted biggest first`() {
    let t = parseDu("1048576\t/D/Users/a/big.mov\n2097152\t/D/Users/a\n2097152\t/D/Users\n307200\t/D/Applications\n2404352\t/D\nnoise\n")
    #expect(t.kids["/D"] == ["/D/Users", "/D/Applications"])
    #expect(t.kids["/D/Users/a"] == ["/D/Users/a/big.mov"])
    #expect(t.size["/D/Users/a/big.mov"] == 1_073_741_824)
}

@Test func `command line comes back from the kernel`() {
    #expect(arguments(getpid()) == CommandLine.arguments)
    #expect(cwd(getpid()) == FileManager.default.currentDirectoryPath)
}

@Test func `move to trash is offered for apps and below your top-level folders`() {
    let home = dataRoot + NSHomeDirectory()
    #expect(trashable(home + "/Downloads/big.zip"))
    #expect(trashable(home + "/Library/Developer/Xcode"))
    #expect(!trashable(home + "/Downloads"))
    #expect(!trashable(home + "/Library/Application Support"))
    #expect(!trashable(home + "/.Trash/old.dmg"))
    #expect(trashable(dataRoot + "/Applications/Xcode.app"))  // uninstalling
    #expect(!trashable(dataRoot + "/Library/Application Support/Foo"))
}

@Test func `trashing a path shrinks every folder above it`() {
    var t = parseDu("1048576\t/D/Users/a/big.mov\n2097152\t/D/Users/a\n2097152\t/D/Users\n2404352\t/D\n")
    t.remove("/D/Users/a/big.mov")
    #expect(t.size["/D/Users/a/big.mov"] == nil)
    #expect(t.kids["/D/Users/a"] == [])
    #expect(t.size["/D"] == 1_388_314_624)  // (2404352 - 1048576) KB
    #expect(parseDu(t.duText).size == t.size)
    t.add("/D/Users/.Trash", 1_073_741_824)  // the file now sits in the Trash: same disk total, new Trash folder
    #expect(t.size["/D"] == 2_462_056_448)
    #expect(t.kids["/D/Users"]?.contains("/D/Users/.Trash") == true)
}

@Test func `only the newest iOS version per device is kept`() {
    let d = "/x/iOS DeviceSupport/"
    let stale = staleVersions([d + "iPad17,3 26.5 (23F77)", d + "iPad17,3 27.0.1 (24A446)", d + "iPad17,3 26.10 (23Z1)", d + "iPhone18,1 26.5.2 (23F84)"])
    #expect(Set(stale) == [d + "iPad17,3 26.5 (23F77)", d + "iPad17,3 26.10 (23Z1)"])
}

@Test func `biggest things: whole apps, files, spread-out folders, never a folder and its contents`() {
    let H = String(home.dropLast()), A = dataRoot + "/Applications", G: Int64 = 1_000_000_000
    var t = Tree()
    for (p, gb) in [(H, 200.0), (H + "/Movies", 30), (H + "/Movies/trip.mov", 20), (H + "/Movies/clips", 10), (H + "/Movies/clips/a", 4),
                    (H + "/Movies/clips/b", 3), (H + "/Movies/clips/c", 3), (H + "/Library", 100), (H + "/.cache", 15),
                    (H + "/Downloads", 6), (H + "/Downloads/x.dmg", 1), (A, 25), (A + "/Unity", 20), (A + "/Unity/Hub.app", 2),
                    (A + "/Unity/2022.3", 18), (A + "/Unity/2022.3/Unity.app", 18), (A + "/Xcode.app", 4)] {
        t.size[p] = Int64(gb * Double(G))
        if p != H && p != A { t.kids[(p as NSString).deletingLastPathComponent, default: []].append(p) }
    }
    let files: Set = [H + "/Movies/trip.mov", H + "/Downloads/x.dmg"]
    let big = candidates(t, isDirectory: { !files.contains($0) && !$0.hasSuffix(".app") }, isPackage: { $0.hasSuffix(".app") })
    #expect(big.map { ($0.path as NSString).lastPathComponent } == ["trip.mov", "Unity.app", "clips", "Xcode.app", "Hub.app", "x.dmg"])
    #expect(big.map(\.kind) == [.file, .app, .folder, .app, .app, .file])
}

@Test func `quit escalates to SIGKILL when a process ignores SIGTERM`() async throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "trap '' TERM; exec /bin/sleep 30"]  // sleep inherits the ignored SIGTERM
    try p.run()
    try await Task.sleep(for: .milliseconds(200))
    stop(nil, [p.processIdentifier], grace: .milliseconds(500))
    try await Task.sleep(for: .milliseconds(250))
    #expect(p.isRunning)  // shrugged off the polite SIGTERM
    try await Task.sleep(for: .seconds(1))
    #expect(!p.isRunning && p.terminationStatus == SIGKILL)
    #expect(started(p.processIdentifier) == 0)
}

@Test func `macOS's own processes drop their com.apple prefix`() {
    #expect(display("com.apple.CoreSimulator.CoreSimulatorService") == "CoreSimulatorService")
    #expect(display("com.apple.WebKit.WebContent") == "WebContent")
    #expect(display("com.docker.backend") == "com.docker.backend")
    #expect(display("python3.12") == "python3.12")
}

@Test func `CPU ticks diff cleanly across wraparound and zero intervals`() {
    #expect(cpuDelta(Ticks(user: 10, system: 5, idle: 85, nice: 0), Ticks(user: 10, system: 5, idle: 85, nice: 0)) == CPU())
    let c = cpuDelta(Ticks(user: .max - 9, system: 100, idle: 200, nice: 0), Ticks(user: 10, system: 110, idle: 260, nice: 10))
    #expect(abs(c.user - 0.3) < 1e-9 && abs(c.system - 0.1) < 1e-9 && abs(c.used - 0.4) < 1e-9)
}

@Test func `per-process CPU rolls up across helpers and XPC services`() {
    let procs = [
        Proc(pid: 1, path: "/Applications/Safari.app/Contents/MacOS/Safari", bytes: 100, cpuTime: 300),
        Proc(pid: 2, path: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", bytes: 50, cpuTime: 900),
        Proc(pid: 3, path: "/opt/homebrew/bin/node", bytes: 20, cpuTime: 50),  // reused PID (< prev): ignored
    ]
    let rates = cpuRates(procs, since: [1: 100, 2: 100, 3: 500], elapsed: 1_000)
    let g = groups(procs, cpu: rates, owner: { [2: 1][$0] })
    #expect(g.first?.name == "Safari")
    #expect(abs((g.first?.cpu ?? 0) - 1.0) < 1e-9)
    #expect(g.last?.cpu == 0)
    #expect(cpuPct(0.034) == "3.4%" && cpuPct(0.124) == "12%")
}

@Test func `menu bar defaults to memory and storage, preserves order, and scales width`() {
    #expect(Bar.normalize(nil) == [.memory, .storage])
    #expect(Bar.normalize([]) == [.memory, .storage])
    #expect(Bar.normalize(["GPU", "Memory", "CPU"]) == [.memory, .cpu, .gpu])
    #expect(gauge([(0.5, nil), (0.5, nil)]).size.width == 13)
    #expect(gauge([(0.5, nil), (0.5, nil), (0.5, nil), (0.5, nil)]).size.width == 27)
}

@Test func `a release is newer by version number, not by text`() {
    #expect(isNewer("v1.10", than: "1.9"))
    #expect(isNewer("v1.3", than: "1.2"))
    #expect(isNewer("v1.3", than: "1.2.2"))
    #expect(isNewer("v1.3.1", than: "1.3"))
    #expect(isNewer("v1.2.1", than: "1.2"))
    #expect(!isNewer("v1.2.1", than: "1.2.1"))
    #expect(!isNewer("v1.2", than: "1.2"))
    #expect(!isNewer("v1.1", than: "1.2"))
}

@Test func `storage filter heading and matching follow the active tab`() {
    #expect(Explorer.Filter.allCases.map(\.heading) == ["Largest items", "Largest apps", "Largest files", "Largest folders", "Safe to clear"])
    let app = Big(path: "/Applications/Xcode.app", bytes: 1, kind: .app)
    let file = Big(path: "/Users/a/big.mov", bytes: 1, kind: .file)
    let folder = Big(path: "/Users/a/clips", bytes: 1, kind: .folder)
    #expect([app, file, folder].filter(Explorer.Filter.all.matches).count == 3)
    #expect([app, file, folder].filter(Explorer.Filter.kind(.app).matches).map(\.kind) == [.app])
    #expect([app, file, folder].filter(Explorer.Filter.kind(.file).matches).map(\.kind) == [.file])
    #expect([app, file, folder].filter(Explorer.Filter.kind(.folder).matches).map(\.kind) == [.folder])
    #expect([app, file, folder].filter(Explorer.Filter.cleanups.matches).isEmpty)
}

@Test func `battery telemetry parses signed watts, health, cycles and remaining time`() {
    let raw: [String: Any] = [
        "CurrentCapacity": 43,
        "MaxCapacity": 100,
        "IsCharging": false,
        "ExternalConnected": false,
        "CycleCount": 33,
        "Voltage": 11427,
        "InstantAmperage": NSNumber(value: Int64(-871)),
        "AvgTimeToEmpty": 204,
        "BatteryData": ["AppleRawMaxCapacity": 8546, "DesignCapacity": 8579],
        "PowerTelemetryData": ["SystemLoad": 12400, "BatteryPower": NSNumber(value: Int64(-12400))],
    ]
    let b = parseBattery(raw)
    #expect(b?.percent == 43)
    #expect(b?.health == 100)
    #expect(b?.cycles == 33)
    #expect(b?.minutesLeft == 204)
    #expect(abs((b?.watts ?? 0) - 12.4) < 0.01)
    #expect(durationText(204) == "3h 24m" && durationText(120) == "2h" && durationText(45) == "45m")
    #expect(watts(12.4) == "12 W" && watts(6.7) == "6.7 W")
}

@Test func `energy impact combines CPU, wakeups and GPU billed energy and rolls up into apps`() {
    let procs = [
        Proc(pid: 1, path: "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser", bytes: 100, cpuTime: 0, wakeups: 12, energy: 2_000_000_000),
        Proc(pid: 2, path: "/Applications/Brave Browser.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", bytes: 50, cpuTime: 0, wakeups: 4, energy: 0),
    ]
    let e = energyRates(procs, cpu: [1: 0.20, 2: 0.10], since: [1: (2, 1_000_000_000), 2: (0, 0)], seconds: 2)
    let g = groups(procs, cpu: [1: 0.20, 2: 0.10], energy: e, owner: { _ in nil })
    // pid 1: 20 + (10/2)*0.5 + (1W/2)*10 = 20 + 2.5 + 5 = 27.5; pid 2: 10 + (4/2)*0.5 = 11.0 => 38.5
    #expect(abs((g.first?.energy ?? 0) - 38.5) < 1e-6)
    #expect(energyScore(38.5) == "38" || energyScore(38.5) == "39")
    #expect(energyScore(4.26) == "4.3")
}

@Test func `nettop parses dotted process names and computes per-app live bandwidth`() {
    let sample1 = ",bytes_in,bytes_out,\npython3.12.1440,1000,500,\nBrave Browser H.10471,50000,10000,\n"
    let sample2 = ",bytes_in,bytes_out,\npython3.12.1440,11000,2500,\nBrave Browser H.10471,150000,30000,\n"
    let s1 = parseNettop(sample1), s2 = parseNettop(sample2)
    #expect(s1[1440]?.name == "python3.12")
    let r = netRates(s2, since: s1, seconds: 2)
    #expect(abs((r[1440]?.down ?? 0) - 5000) < 1e-6)
    #expect(abs((r[1440]?.up ?? 0) - 1000) < 1e-6)
    #expect(abs((r[10471]?.total ?? 0) - 60000) < 1e-6)
    #expect(rate(4_200_000) == "4.2 MB/s" && rate(0) == "0 B/s")
}

@Test func `cleanups and folder drill-down list existing targets sorted biggest first`() {
    var t = Tree()
    let uv = home + ".cache/uv", dd = home + "Library/Developer/Xcode/DerivedData"
    let proj = home + "Documents/Project", sub = proj + "/assets", mov = proj + "/demo.mov"
    t.size = [uv: 600_000_000, dd: 2_400_000_000, proj: 3_000_000_000, sub: 2_000_000_000, mov: 1_000_000_000]
    t.kids[proj] = [sub, mov]
    let items = cleanupItems(t) { $0 == uv || $0 == dd }
    #expect(items.map(\.name) == ["Xcode build data", "uv cache"])
    #expect(items.map(\.bytes) == [2_400_000_000, 600_000_000])
    let kids = folderChildren(proj, in: t, isDirectory: { $0 == sub }, isPackage: { _ in false })
    #expect(kids.map { ($0.path as NSString).lastPathComponent } == ["assets", "demo.mov"])
    #expect(kids.map(\.kind) == [.folder, .file])
}

@Test func `sparkline history enforces min gap and ring limit`() {
    var s: [Sample] = []
    let t0 = Date(timeIntervalSince1970: 1000)
    appendSample(&s, value: 1, at: t0, limit: 3, minGap: 2)
    appendSample(&s, value: 2, at: t0.addingTimeInterval(1), limit: 3, minGap: 2)  // skipped (< minGap)
    appendSample(&s, value: 3, at: t0.addingTimeInterval(2), limit: 3, minGap: 2)
    appendSample(&s, value: 4, at: t0.addingTimeInterval(4), limit: 3, minGap: 2)
    appendSample(&s, value: 5, at: t0.addingTimeInterval(6), limit: 3, minGap: 2)
    #expect(s.map(\.value) == [3, 4, 5])
}

@Test func `threshold alerts honor sustained CPU duration and cooldowns`() {
    var tracker = AlertTracker()
    let t0 = Date(timeIntervalSince1970: 10_000)
    let all = Set(AlertRule.allCases)
    let memCrit = Memory(used: 60, total: 64, pressure: 4)
    let lowDisk: (Int64, Int64) = (10_000_000_000, 1_000_000_000_000)
    let highCPU = CPU(used: 0.95, user: 0.80, system: 0.15)
    let lowBat = Battery(percent: 12, charging: false, plugged: false, watts: 10)

    // First check: mem, storage, battery fire; CPU starts its 60s timer
    let n1 = tracker.check(enabled: all, mem: memCrit, space: lowDisk, cpu: highCPU, battery: lowBat, now: t0)
    #expect(Set(n1.map(\.rule)) == [.memory, .storage, .battery])

    // 30s later: cooldown blocks repeats, CPU still under 60s
    let n2 = tracker.check(enabled: all, mem: memCrit, space: lowDisk, cpu: highCPU, battery: lowBat, now: t0.addingTimeInterval(30))
    #expect(n2.isEmpty)

    // 61s later: sustained high CPU fires!
    let n3 = tracker.check(enabled: all, mem: memCrit, space: lowDisk, cpu: highCPU, battery: lowBat, now: t0.addingTimeInterval(61))
    #expect(n3.map(\.rule) == [.cpu])

    // Plugged in battery does not alert even at 12%
    let pluggedBat = Battery(percent: 12, charging: true, plugged: true, watts: 15)
    let n4 = tracker.check(enabled: [.battery], mem: Memory(), space: (100_000_000_000, 1_000_000_000_000), cpu: CPU(), battery: pluggedBat, now: t0.addingTimeInterval(4000))
    #expect(n4.isEmpty)
}
