import SwiftUI
import AppKit

struct MenuPopover: View {
    @ObservedObject var store: MonitorStore
    private let accent = Color(red: 0.40, green: 0.76, blue: 0.66)
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Image(systemName: "cpu.fill").font(.title2).foregroundColor(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pi Menu Monitor").font(.headline)
                    Text(store.fresh ? "Live · updates every 10 seconds" : store.connection).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if !store.isDemo {
                    Circle().fill(store.fresh ? accent : Color.orange).frame(width: 8, height: 8)
                    Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("Refresh now").disabled(store.busy || store.configuredAddress.isEmpty)
                }
            }
            if let s = store.current {
                metrics(s)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    row("CPU", "\(s.cpu.cores.map(String.init) ?? "—") cores · \(s.cpu.mhz.map(String.init) ?? "—") MHz")
                    row("Memory", capacity(s.memory)); row("SD card", capacity(s.disk))
                    row("Fan", s.fanDetected == false ? "Not detected" : s.fanRpm.map { "\($0) rpm" } ?? "Unknown")
                    if let t = s.throttle {
                        if let active = t.now, !active.isEmpty { row("Throttling now", active.joined(separator: ", ")) }
                        else { row("Throttling", (t.sinceBoot?.isEmpty == true) ? "None since boot" : (t.sinceBoot?.joined(separator: ", ") ?? "Unknown")) }
                    }
                    if let up = s.uptimeS { row("Uptime", "\(up / 3600) h \((up % 3600) / 60) m") }
                    if let canvas = s.canvas { row("Canvas", canvas) }
                    if let claude = s.claudeSessions { row("Claude sessions", "\(claude)") }
                }.font(.system(size: 12))
                if let warning = s.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(.orange)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.10)).cornerRadius(6)
                }
                if let ci = s.ci {
                    DisclosureGroup(isExpanded: $store.showRunners) {
                        if let runners = ci.runners, !runners.isEmpty {
                            ForEach(Array(runners.enumerated()), id: \.offset) { _, r in
                                row(r.name, r.detail)
                            }
                        } else {
                            Text("No runner details available.").foregroundColor(.secondary)
                        }
                    } label: {
                        Text(ci.displayTitle).font(.subheadline).lineLimit(2)
                            .foregroundColor(ci.allowsShutdown ? accent : .primary)
                    }
                }
                if let top = s.top, !top.isEmpty {
                    DisclosureGroup(isExpanded: $store.showProcesses) { ForEach(Array(top.prefix(6).enumerated()), id: \.offset) { _, p in row(p.name, "\(percent(p.cpuPercent)) CPU · \(Int(p.rssMb.rounded())) MB") } } label: { Text("Top processes").font(.subheadline) }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.configuredAddress.isEmpty ? "Connect your Raspberry Pi" : "No fresh metrics").font(.headline)
                    Text(store.configuredAddress.isEmpty ? "Enter the base address of your pi-stats.v1 service below." : "Check the service address and your network connection.").font(.caption).foregroundColor(.secondary)
                    if let last = store.lastReceived { Text("Last response: \(last.formatted(date: .omitted, time: .standard))").font(.caption).foregroundColor(.secondary) }
                }.padding(9).frame(maxWidth: .infinity, alignment: .leading).background(Color.secondary.opacity(0.08)).cornerRadius(8)
            }
            Divider()
            if !store.isDemo && !store.configuredAddress.isEmpty {
                HStack {
                    Button("Open dashboard") { if let url = store.dashboardURL { NSWorkspace.shared.open(url) } }
                    Spacer()
                    Button(store.advanced ? "Done" : "Configure") {
                        store.showShutdown = false
                        store.advanced.toggle()
                    }.disabled(store.shutdownPhase == .sending)
                }
                if !store.advanced { ShutdownControl(store: store) }
            }
            if !store.isDemo && (store.advanced || store.configuredAddress.isEmpty) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pi service address").font(.caption).foregroundColor(.secondary)
                    TextField("http://pi.local:8099", text: $store.draftAddress).textFieldStyle(.roundedBorder).onSubmit { store.applyAddress() }
                    if let error = store.configError { Text(error).font(.caption).foregroundColor(.red) }
                    Text("Use your private network or a trusted tunnel. Plain HTTP is not encrypted.").font(.caption).foregroundColor(.secondary)
                    Button("Apply address") { store.applyAddress() }.keyboardShortcut(.defaultAction)
                }
            }
            HStack {
                Text("\(store.shutdownDestination == nil ? "Read-only" : "SSH shutdown enabled") · v\(PiMenuMonitor.version)")
                    .font(.caption2).foregroundColor(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless)
                    .disabled(store.shutdownPhase == .sending)
            }
        }.padding(14).frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
    }
    private func metrics(_ stats: PiStats) -> some View {
        HStack(spacing: 5) {
            ForEach(columns(for: stats), id: \.label) { c in
                VStack(spacing: 4) {
                    Text(c.label).font(.system(size: 9, weight: .medium)).foregroundColor(.secondary)
                    Text(c.value).font(.system(size: 16, weight: .semibold, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
                }.frame(maxWidth: .infinity).padding(.vertical, 9).background(accent.opacity(0.10)).cornerRadius(7)
            }
        }
    }
    private func row(_ label: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundColor(.secondary)
            Spacer()
            Text(detail).lineLimit(2).multilineTextAlignment(.trailing).help(detail)
        }
    }
    private func capacity(_ c: PiStats.Capacity) -> String {
        String(format: "%.1f / %.1f GiB · %.1f%%", Double(c.usedBytes) / 1073741824, Double(c.totalBytes) / 1073741824, c.percent)
    }
}
