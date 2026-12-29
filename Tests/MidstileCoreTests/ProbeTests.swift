import XCTest
import Carbon.HIToolbox

final class ProbeTests: XCTestCase {
    private let helper = """
    import Carbon.HIToolbox
    import Foundation
    let options = UInt32(CommandLine.arguments[1])!
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(5, UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4142_4344, id: 1), GetApplicationEventTarget(), options, &ref)
    print("helper status \\(status)")
    fflush(stdout)
    Thread.sleep(forTimeInterval: 20)
    """

    func testProbe() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("probe.swift")
        let tool = FileManager.default.temporaryDirectory.appendingPathComponent("probe-tool")
        try helper.write(to: file, atomically: true, encoding: .utf8)
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compile.arguments = ["swiftc", file.path, "-o", tool.path]
        try compile.run(); compile.waitUntilExit()
        for other in [UInt32(0), 1] {
            let process = Process()
            process.executableURL = tool
            process.arguments = [String(other)]
            try process.run()
            Thread.sleep(forTimeInterval: 3)
            for mine in [UInt32(0), 1] {
                var ref: EventHotKeyRef?
                let status = RegisterEventHotKey(5, UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D44_5354, id: 1), GetApplicationEventTarget(), mine, &ref)
                var again: EventHotKeyRef?
                let second = RegisterEventHotKey(5, UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D44_5354, id: 2), GetApplicationEventTarget(), mine, &again)
                print("PROBE other=\(other) mine=\(mine) status=\(status) second=\(second)")
                if let ref { UnregisterEventHotKey(ref) }
                if let again { UnregisterEventHotKey(again) }
            }
            process.terminate(); process.waitUntilExit()
        }
    }
}
