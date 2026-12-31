import Foundation

/// Only a locally entered SSH alias or user@host is accepted. No server data is executable.
struct ShutdownSSH {
    static func validDestination(_ s: String) -> Bool {
        let pattern = #"\A(?:[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}@)?[A-Za-z0-9_][A-Za-z0-9_.-]{0,252}\z"#
        return s.utf8.count <= 318 && s.range(of: pattern, options: .regularExpression) != nil
    }

    static func run(_ destination: String, completion: @escaping (Bool) -> Void) {
        execute(command(for: destination), timeout: 12, completion: completion)
    }

    // Construct separately so tests can inspect the complete invocation without running SSH.
    static func command(for destination: String) -> Process? {
        guard validDestination(destination) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = [
            "-n", "-T", "-a", "-x",
            "-oBatchMode=yes", "-oPreferredAuthentications=publickey",
            "-oStrictHostKeyChecking=yes", "-oVerifyHostKeyDNS=no", "-oUpdateHostKeys=no",
            "-oClearAllForwardings=yes", "-oTunnel=no", "-oPermitLocalCommand=no",
            "-oControlMaster=no", "-oControlPath=none", "-oForkAfterAuthentication=no",
            "-oConnectionAttempts=1", "-oConnectTimeout=5",
            "--", destination, "sudo -n systemctl poweroff"
        ]
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    static func execute(_ process: Process?, timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let success = process.map { waitForExit($0, timeout: timeout) } ?? false
            DispatchQueue.main.async { completion(success) }
        }
    }

    private static func waitForExit(_ process: Process, timeout: TimeInterval) -> Bool {
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { return false }
        guard exited.wait(timeout: .now() + timeout) == .success else {
            if process.isRunning { process.terminate() }
            if exited.wait(timeout: .now() + 0.5) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            return false
        }
        return process.terminationReason == .exit && process.terminationStatus == 0
    }
}
