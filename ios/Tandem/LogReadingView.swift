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
            VStack(alignment: .leading, spacing: Theme.space6) {
                Text("Log a reading")
                    .font(PatientTypography.page)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)

                Panel {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        TextField("Blood pressure", text: $typed, prompt: Text("120/80").foregroundStyle(Theme.muted))
                            .font(Theme.text(34, .semibold, relativeTo: .largeTitle))
                            .foregroundStyle(Theme.ink)
                            .keyboardType(.numbersAndPunctuation)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .padding(.horizontal, Theme.space3)
                            .frame(minHeight: Theme.patientTarget)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.controlRadius)
                                    .strokeBorder(focused ? Theme.focus : Theme.controlBorder, lineWidth: focused ? 2 : 1)
                                    .allowsHitTesting(false)
                            }

                        if let problem {
                            Text(problem)
                                .font(Theme.label(12, .regular))
                                .foregroundStyle(Theme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button("Save reading", action: save)
                            .buttonStyle(CoachButtonStyle())
                            .disabled(typed.isEmpty)
                    }
                }

                if !saved.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.space3) {
                        SectionLabel(text: "Sent to your care team")
                        Panel {
                            VStack(alignment: .leading, spacing: Theme.space2) {
                                ForEach(Array(saved.enumerated()), id: \.offset) { idx, entry in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(entry.when, style: .time)
                                            .font(Theme.label(12, .regular))
                                            .foregroundStyle(Theme.muted)
                                        Spacer()
                                        // Echoed back exactly. No colour, no verdict.
                                        Text(entry.value)
                                            .font(Theme.text(16))
                                            .foregroundStyle(Theme.ink)
                                    }
                                    if idx < saved.count - 1 { Divider().overlay(Theme.hairline) }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Theme.space2) {
                    Divider().overlay(Theme.hairline)
                    DataRow(key: "Recorded as", value: "Patient-reported")
                    DataRow(key: "Reviewed by", value: "Your care team")
                }
            }
            .padding(Theme.space6)
            .frame(maxWidth: Theme.patientWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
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
