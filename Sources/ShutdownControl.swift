import SwiftUI

struct ShutdownControl: View {
    @ObservedObject var store: MonitorStore

    var body: some View {
        DisclosureGroup(isExpanded: $store.showShutdown) {
            VStack(alignment: .leading, spacing: 8) {
                if let target = store.shutdownDestination {
                    actions(for: target)
                } else {
                    setup
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        } label: {
            HStack {
                Label("Shut down the Pi", systemImage: "power")
                Spacer()
                Text(status).foregroundColor(.secondary).font(.caption)
            }
        }
    }

    private var status: String {
        if store.shutdownDestination == nil { return "Set up" }
        switch store.shutdownPhase {
        case .idle: return store.shutdownBlock == nil ? "" : "Unavailable"
        case .confirming: return "Confirm"
        case .checking: return "Checking CI…"
        case .sending: return "Sending…"
        case .sent: return "Request sent"
        case .unconfirmed: return "Check Pi"
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Metrics · \(store.configuredAddress)").foregroundColor(.secondary)
            Text("Enter the SSH destination for this same Pi.")
            TextField("SSH alias or user@host", text: $store.draftDestination)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("SSH destination")
            if !store.draftDestination.isEmpty && !ShutdownSSH.validDestination(store.draftDestination) {
                Text("Use an SSH alias or user@host without spaces or options.").foregroundColor(.orange)
            } else {
                Text(store.fresh ? "Requires a trusted host, SSH key and passwordless permission to power off."
                     : "Connect to the Pi before enabling shutdown.").foregroundColor(.secondary)
            }
            Button("Enable shutdown") { store.enableShutdown() }
                .disabled(!store.fresh || !ShutdownSSH.validDestination(store.draftDestination))
        }
    }

    @ViewBuilder private func actions(for target: String) -> some View {
        if store.shutdownPhase != .confirming {
            Text("SSH destination · \(target)").fontWeight(.medium)
        }
        switch store.shutdownPhase {
        case .idle:
            if let message = store.shutdownMessage { Text(message).foregroundColor(.orange) }
            if let reason = store.shutdownBlock {
                Text(reason).foregroundColor(.secondary)
            } else {
                Label("No CI job is running", systemImage: "checkmark.circle").foregroundColor(.green)
            }
            HStack {
                Button("Disable") { store.disableShutdown() }
                    .help("Forget this SSH destination")
                Spacer()
                Button("Shut down…") { store.beginShutdown() }
                    .disabled(store.shutdownBlock != nil || store.busy)
            }
        case .confirming:
            Label("Shut down \(target)?", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundColor(.orange)
            Text("CI is idle at \(store.configuredAddress).")
            Text("Other work will stop. You may need to press the Pi’s power button to restart it.")
            HStack {
                Button("Shut down now", role: .destructive) { store.confirmShutdown() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(store.shutdownBlock != nil || store.busy)
                Spacer()
                Button("Cancel") { store.cancelShutdown() }
            }
        case .checking:
            HStack {
                Text("Rechecking CI…")
                Spacer()
                Button("Cancel") { store.cancelShutdown() }
            }
        case .sending:
            Text("Sending shutdown request…")
        case .sent, .unconfirmed:
            Text(store.shutdownPhase == .sent
                 ? "Shutdown requested. The Pi may go offline shortly."
                 : "SSH did not confirm shutdown. Check the Pi before trying again.")
            Button("Dismiss") { store.acknowledgeShutdown() }
        }
    }
}
