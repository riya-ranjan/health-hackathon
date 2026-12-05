import SwiftUI

/// The provider's panel: measure performance, then the worklist ranked by which
/// open gap is most worth closing next.
struct ProviderPanelView: View {
    let payload: Payload
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    measurePerformance
                    worklist
                    unverifiableNote
                    economics
                    syntheticNote
                    provenance
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 32)
            }
            .background(Theme.ground)
            .navigationDestination(for: WorklistItem.self) { item in
                if let patient = payload.patients[item.patientId] {
                    ProviderPatientView(patient: patient, item: item, payload: payload)
                }
            }
            .onAppear {
                // `-detail` opens straight to the top-ranked patient, so the demo
                // can start on the case worth talking about.
                if ProcessInfo.processInfo.arguments.contains("-detail"),
                   path.isEmpty, let first = payload.worklist.first {
                    path.append(first)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tandem").font(Theme.serif(27, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Text("MY \(String(payload.measurementYear))")
                    .font(Theme.label(12)).foregroundStyle(Theme.muted)
            }
            Text("\(payload.dataSource.patientsAlive) patients · \(payload.economics.totalOpenGaps) need an action")
                .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
            // FDA Criterion 4(a): the intended use, stated in the interface.
            Text("Panel management · not for time-critical decisions")
                .font(Theme.label(11, .regular)).foregroundStyle(Theme.muted)
        }
    }

    private var measurePerformance: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Measure performance")
            ForEach(payload.orderedMeasures, id: \.id) { m in
                if let perf = payload.performance[m.id] {
                    Panel {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(m.title)
                                        .font(Theme.serif(16, .medium))
                                        .foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    // Criterion 4(c): name the guideline, in the UI.
                                    Text(m.programs.display)
                                        .font(Theme.label(10, .regular))
                                        .foregroundStyle(Theme.muted)
                                }
                                Spacer(minLength: 8)
                                Text(String(format: "%.1f%%", perf.rate))
                                    .font(Theme.serif(24, .semibold))
                                    .foregroundStyle(Theme.ink)
                            }
                            StatusBar(perf: perf)
                            Text(perf.breakdown)
                                .font(Theme.label(11, .regular))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
    }

    private var worklist: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(text: "Worklist")
                Spacer()
                Text("ranked").font(Theme.label(10, .regular)).foregroundStyle(Theme.muted)
            }
            ForEach(payload.worklist) { item in
                NavigationLink(value: item) {
                    WorklistRow(item: item)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A gap we cannot verify is shown as such, never as closed.
    /// FDA Criterion 4(d) requires surfacing missing or unexpected input data.
    @ViewBuilder
    private var unverifiableNote: some View {
        let count = payload.performance.values.reduce(0) { $0 + $1.unverifiable }
        if count > 0 {
            Panel(padding: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(count) can't be scored")
                        .font(Theme.label(13, .semibold)).foregroundStyle(Theme.ink)
                    Text("Missing data. Never counted as met.")
                        .font(Theme.label(12, .regular)).foregroundStyle(Theme.muted)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.slate.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
        }
    }

    private var economics: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Open gap value")
            Panel {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(money(payload.economics.lowTotalUsd))
                            .font(Theme.serif(24, .semibold))
                        Text("–").font(Theme.serif(18)).foregroundStyle(Theme.muted)
                        Text(money(payload.economics.highTotalUsd))
                            .font(Theme.serif(24, .semibold))
                    }
                    .foregroundStyle(Theme.ink)

                    Text("Range across published payer schedules")
                        .font(Theme.label(11, .regular)).foregroundStyle(Theme.muted)

                    Divider().overlay(Theme.hairline)

                    ForEach(payload.economics.perMeasure) { mv in
                        if mv.available, let lo = mv.lowUsd, let hi = mv.highUsd {
                            DataRow(
                                key: "\(mv.measure) · \(mv.openGaps) open",
                                value: "\(money(lo))–\(money(hi)) / gap"
                            )
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var syntheticNote: some View {
        if let adj = payload.dataSource.adjustments, adj.adjusted {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Synthetic data notice")
                Panel(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(adj.what)
                            .font(Theme.label(13, .semibold))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(adj.why)
                            .font(Theme.label(11, .regular))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Divider().overlay(Theme.hairline)
                        DataRow(key: "Patients adjusted", value: "\(adj.patientsAdjusted)")
                        DataRow(key: "Reproducible with seed", value: "\(adj.seed)")
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Theme.persimmon.opacity(0.45),
                                      style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
            }
        }
    }

    private var provenance: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(Theme.hairline)
            DataRow(key: "Data", value: "Synthetic · Synthea")
            DataRow(key: "Statuses", value: "Computed by rule")
            DataRow(key: "Language model", value: payload.modelBackend)
            DataRow(key: "Built", value: payload.generated)
        }
    }

    private func money(_ v: Double) -> String {
        v >= 1000
            ? "$\(Int(v / 1000))," + String(format: "%03d", Int(v) % 1000)
            : "$\(Int(v))"
    }
}

/// Met / open / unverifiable as proportions of the denominator.
struct StatusBar: View {
    let perf: Performance

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Rectangle().fill(Theme.green)
                    .frame(width: geo.size.width * perf.metFraction)
                Rectangle().fill(Theme.persimmon)
                    .frame(width: geo.size.width * perf.gapFraction)
                Rectangle().fill(Theme.slate)
                    .frame(width: geo.size.width * perf.unverifiableFraction)
                Rectangle().fill(Theme.hairline)
            }
        }
        .frame(height: 7)
        .clipShape(Capsule())
    }
}

struct WorklistRow: View {
    let item: WorklistItem

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Theme.tint(for: item.topStatus))
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name)
                        .font(Theme.serif(16, .medium))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 6)
                    Text(item.demographics)
                        .font(Theme.label(11, .regular))
                        .foregroundStyle(Theme.muted)
                }

                Text(item.reason)
                    .font(Theme.label(12, .regular))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    Chip(text: item.chip, filled: true, tint: Theme.tint(for: item.topStatus))
                    // Which route to success is reachable for this person.
                    if let route = item.routeLabel {
                        Chip(text: route, filled: false, tint: Theme.muted)
                    }
                    if item.openCount > 1 {
                        Chip(text: "+\(item.openCount - 1) more", filled: false, tint: Theme.muted)
                    }
                }
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct Chip: View {
    let text: String
    let filled: Bool
    let tint: Color

    var body: some View {
        Text(text)
            .font(Theme.label(10, .semibold))
            .foregroundStyle(filled ? Theme.card : Theme.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(filled ? tint : Theme.hairline.opacity(0.5))
            .clipShape(Capsule())
    }
}

extension WorklistItem: Hashable {
    static func == (a: WorklistItem, b: WorklistItem) -> Bool { a.patientId == b.patientId }
    func hash(into h: inout Hasher) { h.combine(patientId) }
}
