import SwiftUI

/// Log a home blood-pressure reading.
///
/// The reading is recorded as a discrete value and echoed back verbatim. It is
/// deliberately not interpreted, flagged, or trended for the patient: that would
/// be a reading interpretation, which this side of the app must not do.
struct LogReadingView: View {
    let patient: Patient

    @State private var typed = ""
    @State private var saved: [(value: String, when: Date)] = []
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Log a reading").font(Theme.serif(27, .semibold)).foregroundStyle(Theme.ink)
                    Text("From your home cuff")
                        .font(Theme.label(13, .regular)).foregroundStyle(Theme.muted)
                }

                Panel {
                    VStack(alignment: .leading, spacing: 13) {
                        TextField("120/80", text: $typed)
                            .font(Theme.serif(34, .semibold))
                            .foregroundStyle(Theme.ink)
                            .keyboardType(.numbersAndPunctuation)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(save)

                        Divider().overlay(Theme.hairline)

                        if let problem {
                            Text(problem)
                                .font(Theme.label(12, .regular))
                                .foregroundStyle(Theme.persimmon)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button("Save reading", action: save)
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(typed.isEmpty)
                            .opacity(typed.isEmpty ? 0.45 : 1)
                    }
                }

                if !saved.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Sent to your care team")
                        Panel {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(saved.enumerated()), id: \.offset) { idx, entry in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(entry.when, style: .time)
                                            .font(Theme.label(12, .regular))
                                            .foregroundStyle(Theme.muted)
                                        Spacer()
                                        // Echoed back exactly. No colour, no verdict.
                                        Text(entry.value)
                                            .font(Theme.serif(16))
                                            .foregroundStyle(Theme.ink)
                                    }
                                    if idx < saved.count - 1 { Divider().overlay(Theme.hairline) }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Divider().overlay(Theme.hairline)
                    DataRow(key: "Recorded as", value: "Patient-reported")
                    DataRow(key: "Reviewed by", value: "Your care team")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        .onTapGesture { focused = false }
    }

    /// Mirrors the engine's `parse_reading`: accepts the loose forms people type,
    /// and refuses an implausible value rather than storing it.
    private func save() {
        guard let parsed = Self.parse(typed) else {
            problem = "Enter a reading like 128/82."
            return
        }
        guard (60...260).contains(parsed.systolic), (30...160).contains(parsed.diastolic) else {
            problem = "That reading looks off. Check the cuff and re-enter."
            return
        }
        guard parsed.systolic > parsed.diastolic else {
            problem = "The top number should be the larger one."
            return
        }
        saved.insert((value: "\(parsed.systolic)/\(parsed.diastolic)", when: Date()), at: 0)
        typed = ""
        problem = nil
        focused = false
    }

    static func parse(_ raw: String) -> (systolic: Int, diastolic: Int)? {
        let normalized = raw
            .replacingOccurrences(of: " over ", with: "/")
            .replacingOccurrences(of: " on ", with: "/")
            .replacingOccurrences(of: "-", with: "/")
        let numbers = normalized
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
        guard numbers.count >= 2 else { return nil }
        return (numbers[0], numbers[1])
    }
}
