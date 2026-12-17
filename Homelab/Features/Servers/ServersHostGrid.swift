import SwiftUI
import Charts

/// Raster met serverkaarten: status, schijfring, laatste update en een sparkline van het schijfgebruik.
struct FleetHostGrid: View {
    let ov: FleetOverview
    @Binding var confirm: FleetConfirm?
    @Environment(ServersStore.self) private var store

    private var sorted: [FleetHost] {
        let order = ["failed": 0, "unreachable": 0, "interrupted": 1]
        return ov.hosts.sorted { a, b in
            let oa = order[a.status] ?? 2, ob = order[b.status] ?? 2
            if oa != ob { return oa < ob }
            return (a.pct ?? 0) > (b.pct ?? 0)
        }
    }

    private var runningStatus: [String: String] {
        Dictionary((ov.running?.hosts ?? []).map { ($0.host, $0.status) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        let live = runningStatus
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: DS.tileSpacing)], spacing: DS.tileSpacing) {
            ForEach(sorted) { h in
                Button {
                    store.sheet = .host(h.host)
                } label: {
                    FleetHostCard(host: h, th: ov.thresholds, busy: live[h.host] == "running")
                }
                .buttonStyle(FleetCardButtonStyle())
                .accessibilityIdentifier("host-\(h.host)")
                .contextMenu {
                    Button { store.sheet = .host(h.host) } label: { Label("Details", systemImage: "info.circle") }
                    Button { confirm = FleetConfirm(action: .update, host: h.host) } label: {
                        Label("Bijwerken", systemImage: FleetFormat.updateSymbol)
                    }
                    .disabled(store.isBusy)
                    Button { confirm = FleetConfirm(action: .disk, host: h.host) } label: {
                        Label("Schijfcontrole", systemImage: FleetFormat.diskSymbol)
                    }
                    .disabled(store.isBusy)
                    if let ip = h.ip, !ip.isEmpty {
                        Button { UIPasteboard.general.string = ip; Haptics.success() } label: {
                            Label("Kopieer IP (\(ip))", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
    }
}

/// Lichte indruk-animatie voor kaarten.
private struct FleetCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct FleetHostCard: View {
    let host: FleetHost
    let th: FleetThresholds
    let busy: Bool

    private var tone: StatusKind? { FleetFormat.diskTone(host.pct, th) }
    private var isProblem: Bool { host.status == "failed" || host.status == "unreachable" }

    private var dot: StatusKind {
        if busy { return .info }
        if host.status == "ok" { return .ok }
        if host.status == "unknown" { return .neutral }
        return .fail
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.tileRadius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                if busy {
                    StatusDot(kind: dot)
                        .phaseAnimator([false, true]) { v, on in v.opacity(on ? 0.3 : 1) } animation: { _ in .easeInOut(duration: 0.6) }
                } else {
                    StatusDot(kind: dot)
                }
                Text(FleetFormat.shortName(host.host))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            HStack(alignment: .center) {
                FleetDiskRing(pct: host.pct, tone: tone)
                Spacer(minLength: 6)
                FleetSparkline(points: host.diskHist, tone: tone)
            }
            VStack(alignment: .leading, spacing: 2) {
                groupLine
                updateLine
                detailLine
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: shape)
        .overlay {
            if let border { shape.strokeBorder(border, lineWidth: 1.5) }
        }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    private var border: Color? {
        if isProblem { return .red.opacity(0.7) }
        if tone == .warn || tone == .fail { return .orange.opacity(0.7) }
        return nil
    }

    /// "2,9 GB van 3,9 GB", korter ("15,2 van 47,1 GB") als het niet past; nooit krimpende tekst.
    @ViewBuilder
    private var groupLine: some View {
        if let size = host.size, size > 0 {
            let used = FleetFormat.bytes(host.used), total = FleetFormat.bytes(size)
            let sameUnit = used.suffix(3) == total.suffix(3)
            ViewThatFits(in: .horizontal) {
                Text("\(used) van \(total)")
                Text(sameUnit ? "\(used.dropLast(3)) van \(total)" : "\(used) van \(total)")
            }
        } else {
            Text(host.isDocker ? "Docker-host" : "Systeem-host")
        }
    }

    /// Eén regel: "Bijgewerkt zo 13 dec" (dag zonder tijd), of de fout.
    private var updateLine: Text {
        if let lu = host.lastUpdate {
            if lu.status == "failed" || lu.status == "unreachable" {
                let what = lu.status == "unreachable" ? "onbereikbaar" : "mislukt"
                return Text("Update \(Text(what).fontWeight(.semibold).foregroundStyle(.red)) \(FleetFormat.day(lu.t))")
            }
            return Text("Bijgewerkt \(Text(FleetFormat.day(lu.t)).fontWeight(.semibold).foregroundStyle(.primary))")
        }
        if host.lastSeen != nil {
            return Text("Gecontroleerd \(Text(FleetFormat.ago(host.lastSeen)).fontWeight(.semibold).foregroundStyle(.primary))")
        }
        return Text("Nog geen gegevens")
    }

    /// Wat de laatste update deed; lege regel (gelijke kaarthoogte) als er niets te melden is.
    @ViewBuilder
    private var detailLine: some View {
        if let lu = host.lastUpdate, lu.status != "failed", lu.status != "unreachable" {
            let pk = lu.packages > 0 ? FleetFormat.plural(lu.packages, "pakket", "pakketten") : "geen nieuwe pakketten"
            if host.isDocker && lu.containers > 0 {
                ViewThatFits(in: .horizontal) {
                    Text("\(pk) · \(FleetFormat.plural(lu.containers, "container", "containers"))")
                    Text(pk)
                }
            } else {
                Text(pk)
            }
        } else {
            Text(" ").accessibilityHidden(true)
        }
    }
}

/// Ring met het schijfpercentage (groen/oranje/rood).
struct FleetDiskRing: View {
    let pct: Int?
    let tone: StatusKind?
    var size: CGFloat = 54
    var lineWidth: CGFloat = 6

    var body: some View {
        let value = Double(min(100, max(0, pct ?? 0))) / 100
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: value)
                .stroke((tone?.color ?? .gray).gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: value)
            Text(pct.map { "\($0)%" } ?? "–")
                .font(.system(size: size * 0.24, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Schijf \(pct.map { "\($0) procent" } ?? "onbekend")")
    }
}

/// Kleine lijngrafiek van het schijfgebruik (laatste 30 metingen).
struct FleetSparkline: View {
    let points: [FleetDiskPoint]
    let tone: StatusKind?

    var body: some View {
        let pts = points.filter { $0.pct != nil }
        if pts.count >= 2, let last = pts.last {
            let values = pts.compactMap(\.pct)
            let lo = max(0, (values.min() ?? 0) - 5)
            let hi = min(100, (values.max() ?? 100) + 5)
            let color = tone?.color ?? .gray
            Chart {
                ForEach(pts) { p in
                    LineMark(x: .value("Tijd", p.date), y: .value("Schijf", p.pct ?? 0))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(color)
                }
                PointMark(x: .value("Tijd", last.date), y: .value("Schijf", last.pct ?? 0))
                    .symbolSize(22)
                    .foregroundStyle(color)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: lo...max(hi, lo + 1))
            .chartLegend(.hidden)
            .frame(width: 78, height: 28)
            .accessibilityHidden(true)
        }
    }
}
