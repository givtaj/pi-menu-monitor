import Foundation

@main struct ShutdownSSHTests {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }

        for value in ["pi", "lab-pi_2", "my.user@pi.local", "user@192.0.2.1", "_test@host"] {
            check(ShutdownSSH.validDestination(value), "Rejected a valid destination")
        }
        for value in ["", "-V", "-oProxyCommand=x", "-u@host", "user@-host", "@host", "user@",
                      "a@b@c", " user", "user ", "u\th", "host\n", "host\0", "höst", "pi:22",
                      "ssh://example.invalid", "host;true", "host|x", "$(example)", "ho'st", "h*",
                      String(repeating: "a", count: 254)] {
            check(ShutdownSSH.command(for: value) == nil, "Accepted an invalid destination")
        }

        // Inspect only. The real SSH command is never passed to the process runner.
        let alias = "test@metrics.invalid"
        let ssh = ShutdownSSH.command(for: alias)!
        let args = ssh.arguments!
        check(ssh.executableURL?.path == "/usr/bin/ssh", "Expected an absolute SSH path")
        check(args.suffix(3) == ["--", alias, "sudo -n systemctl poweroff"], "Unexpected remote action")
        for option in ["-n", "-T", "-a", "-x", "-oBatchMode=yes", "-oPreferredAuthentications=publickey",
                       "-oStrictHostKeyChecking=yes", "-oClearAllForwardings=yes", "-oControlPath=none",
                       "-oPermitLocalCommand=no", "-oConnectTimeout=5"] {
            check(args.contains(option), "Missing \(option)")
        }
        check(ssh.environment?["SSH_ASKPASS_REQUIRE"] == "never", "No askpass prompt")
        check([ssh.standardInput, ssh.standardOutput, ssh.standardError].allSatisfy {
            ($0 as? FileHandle) === FileHandle.nullDevice
        }, "All streams must be disconnected")

        // Exercise the runner with harmless local substitutes only.
        func fake(_ path: String, _ arguments: [String] = []) -> Process {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            return process
        }
        func expect(_ process: Process?, _ expected: Bool, timeout: TimeInterval = 2) {
            var results = [Bool]()
            ShutdownSSH.execute(process, timeout: timeout) { success in
                check(Thread.isMainThread, "Callback arrived off main")
                results.append(success)
            }
            check(results.isEmpty, "Callback must be asynchronous")
            let limit = Date().addingTimeInterval(timeout + 1)
            while results.isEmpty && Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            check(results == [expected], "Expected exactly one result of \(expected)")
        }
        expect(nil, false)
        expect(fake("/usr/bin/true"), true)
        expect(fake("/usr/bin/false"), false)
        expect(fake("/dev/null/missing"), false)
        let slow = fake("/bin/sleep", ["3"])
        expect(slow, false, timeout: 0.1)
        check(!slow.isRunning, "Timed-out process still running")
        print("\(count) shutdown SSH assertions passed using local substitutes")
    }
}
