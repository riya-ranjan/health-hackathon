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
            VStack(alignment: .leading, spacing: CoachTokens.space6) {
                Text("Log a reading")
                    .font(CoachTokens.page)
                    .accessibilityAddTraits(.isHeader)

                CoachCard {
                    VStack(alignment: .leading, spacing: CoachTokens.space3) {
                        TextField("Blood pressure", text: $typed, prompt: Text("120/80").foregroundStyle(CoachTokens.muted))
                            .font(CoachTokens.patientBodyStrong)
                            .keyboardType(.numbersAndPunctuation)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .padding(.horizontal, CoachTokens.space3)
                            .frame(minHeight: CoachTokens.patientTarget)
                            .background(CoachTokens.surface, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
                            .overlay {
                                RoundedRectangle(cornerRadius: CoachTokens.controlRadius)
                                    .strokeBorder(focused ? Theme.focus : CoachTokens.controlBorder, lineWidth: focused ? 2 : 1)
                                    .allowsHitTesting(false)
                            }

                        if let problem {
                            Text(problem)
                                .font(CoachTokens.label)
                                .foregroundStyle(CoachTokens.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button("Save reading", action: save)
                            .buttonStyle(CoachButtonStyle())
                            .disabled(typed.isEmpty)
                    }
                }

                if !saved.isEmpty {
                    VStack(alignment: .leading, spacing: CoachTokens.space3) {
                        SectionLabel(text: "Sent to your care team")
                        CoachCard {
                            VStack(alignment: .leading, spacing: CoachTokens.space2) {
                                ForEach(Array(saved.enumerated()), id: \.offset) { idx, entry in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(entry.when, style: .time)
                                            .font(CoachTokens.label)
                                            .foregroundStyle(CoachTokens.muted)
                                        Spacer()
                                        // Echoed back exactly. No colour, no verdict.
                                        Text(entry.value)
                                            .font(CoachTokens.patientBody)
                                    }
                                    if idx < saved.count - 1 { Divider().overlay(CoachTokens.border) }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: CoachTokens.space2) {
                    Divider().overlay(CoachTokens.border)
                    PatientDetailRow(key: "Recorded as", value: "Patient-reported")
                    PatientDetailRow(key: "Reviewed by", value: "Your care team")
                }
            }
            .padding(CoachTokens.space6)
            .frame(maxWidth: CoachTokens.patientWidth)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(CoachTokens.text)
        .background(CoachTokens.canvas.ignoresSafeArea())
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
