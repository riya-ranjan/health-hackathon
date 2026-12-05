import SwiftUI
import UIKit

struct VisitQuestionnaireView: View {
    let store: any AppointmentService
    let appointment: VisitAppointment

    @Environment(\.dismiss) private var dismiss
    @State private var systolic = ""
    @State private var diastolic = ""
    @State private var symptoms = ""
    @State private var chestPain = false
    @State private var shortnessOfBreath = false
    @State private var adherence: VisitQuestionnaire.Adherence?
    @State private var questions = ""
    @State private var error: String?
    @FocusState private var editing: Field?

    private enum Field: Hashable { case systolic, diastolic, symptoms, questions }
    private var needsUrgentMessage: Bool {
        chestPain || shortnessOfBreath || (Int(systolic) ?? 0) >= 180 || (Int(diastolic) ?? 0) >= 120
    }

    var body: some View {
        VisitPage {
            VisitHeading(title: "Before your visit")
            VisitCard {
                VStack(alignment: .leading, spacing: 12) {
                    VisitSectionTitle(title: "Blood pressure")
                    Text("Enter a recent home reading, if you have one.")
                        .foregroundStyle(VisitTokens.muted)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { pressureFields(horizontal: true) }
                        VStack(spacing: 12) { pressureFields(horizontal: false) }
                    }
                    if (Int(systolic) ?? 0) >= 180 || (Int(diastolic) ?? 0) >= 120 {
                        urgentMessage
                    }
                }
            }
            VisitCard {
                VStack(alignment: .leading, spacing: 12) {
                    VisitSectionTitle(title: "How are you feeling?")
                    Text("Check any symptoms you have right now.").foregroundStyle(VisitTokens.muted)
                    Toggle("Chest pain", isOn: $chestPain).frame(minHeight: VisitTokens.touchTarget)
                    Toggle("Shortness of breath", isOn: $shortnessOfBreath).frame(minHeight: VisitTokens.touchTarget)
                    if chestPain || shortnessOfBreath {
                        urgentMessage
                    }
                    textInput("Other symptoms or concerns", text: $symptoms, field: .symptoms)
                }
            }
            VisitCard {
                VStack(alignment: .leading, spacing: 12) {
                    VisitSectionTitle(title: "Blood pressure medicine")
                    Text("In the last 7 days, how often did you take it as prescribed?")
                    Menu {
                        Button("Skip this question") { adherence = nil }
                        ForEach(VisitQuestionnaire.Adherence.allCases, id: \.self) { answer in
                            Button(answer.rawValue) { adherence = answer }
                        }
                    } label: {
                        Label(adherence?.rawValue ?? "Choose an answer", systemImage: "chevron.up.chevron.down")
                    }
                    .buttonStyle(VisitActionStyle(primary: false))
                    .accessibilityLabel("Blood pressure medicine in the last 7 days")
                    .accessibilityValue(adherence?.rawValue ?? "No answer")
                }
            }
            VisitCard {
                VStack(alignment: .leading, spacing: 12) {
                    VisitSectionTitle(title: "Questions for your clinician")
                    textInput("Questions you’d like to discuss", text: $questions, field: .questions)
                }
            }

            if let error {
                Text(error).foregroundStyle(VisitTokens.danger)
            }
            Text("Your visit stays booked even if you skip this form.")
                .font(VisitTokens.label)
                .foregroundStyle(VisitTokens.muted)
            Button("Save answers", action: save).buttonStyle(VisitActionStyle())
            Text("Demo only. This form is not monitored for emergencies.")
                .font(VisitTokens.label)
                .foregroundStyle(VisitTokens.muted)
        }
        .navigationTitle("Pre-visit form")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = nil }.font(VisitTokens.bodyStrong)
            }
        }
        .onAppear(perform: load)
        .onChange(of: needsUrgentMessage) { _, urgent in
            if urgent {
                UIAccessibility.post(notification: .announcement, argument: "Call 911 or your care team now.")
            }
        }
    }

    private var urgentMessage: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Urgent: Call 911 or your care team now", systemImage: "exclamationmark.triangle")
                .font(VisitTokens.bodyStrong)
            Text("Call 911 now for chest pain or shortness of breath. If you have a very high reading without symptoms, call your care team now. Don’t wait for this visit.")
        }
        .foregroundStyle(VisitTokens.danger)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(VisitTokens.dangerBackground, in: RoundedRectangle(cornerRadius: VisitTokens.controlRadius))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func pressureFields(horizontal: Bool) -> some View {
        pressureField("Top (systolic)", value: $systolic, field: .systolic, horizontal: horizontal)
        pressureField("Bottom (diastolic)", value: $diastolic, field: .diastolic, horizontal: horizontal)
    }

    private func pressureField(_ label: String, value: Binding<String>, field: Field, horizontal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(VisitTokens.labelStrong)
                .fixedSize(horizontal: horizontal, vertical: true)
                .accessibilityHidden(true)
            TextField("mmHg", text: value)
                .keyboardType(.numberPad)
                .focused($editing, equals: field)
                .accessibilityLabel("\(label) blood pressure in millimeters of mercury")
                .modifier(VisitInputStyle())
        }
    }

    private func textInput(_ label: String, text: Binding<String>, field: Field) -> some View {
        TextField(label, text: text, axis: .vertical)
            .lineLimit(2...5)
            .focused($editing, equals: field)
            .accessibilityLabel(label)
            .modifier(VisitInputStyle())
    }

    private func load() {
        guard let form = appointment.questionnaire else { return }
        symptoms = form.chiefConcern ?? ""
        questions = form.questionsForClinician ?? ""
        for item in form.observations {
            switch (item.metric, item.value) {
            case (.systolic, .number(let value)): systolic = String(value)
            case (.diastolic, .number(let value)): diastolic = String(value)
            case (.chestPain, .flag(let value)): chestPain = value
            case (.shortnessOfBreath, .flag(let value)): shortnessOfBreath = value
            case (.adherence, .text(let value)): adherence = .init(rawValue: value)
            default: break
            }
        }
    }

    private func save() {
        for value in [systolic, diastolic] where !value.isEmpty {
            guard let number = Int(value), number > 0 else {
                error = "Enter a whole number for each blood pressure value, or leave it blank."
                return
            }
        }
        let question = questions.trimmingCharacters(in: .whitespacesAndNewlines)
        let symptom = symptoms.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = appointment.questionnaireId ?? UUID()
        let now = Date.now
        var observationIDs = Dictionary(uniqueKeysWithValues:
            (appointment.questionnaire?.observations ?? []).map { ($0.metric, $0) })
        var observations: [VisitObservation] = []
        func add(_ metric: VisitObservation.Metric, _ value: VisitObservation.Value, unit: String? = nil, observedAt: Date? = nil) {
            if let previous = observationIDs.removeValue(forKey: metric), previous.value == value {
                observations.append(previous)
            } else {
                observations.append(VisitObservation(id: UUID(), patientId: appointment.patientId, metric: metric,
                                                     value: value, unit: unit, observedAt: observedAt, recordedAt: now,
                                                     messageRef: id))
            }
        }
        if let value = Int(systolic) { add(.systolic, .number(value), unit: "mmHg") }
        if let value = Int(diastolic) { add(.diastolic, .number(value), unit: "mmHg") }
        if !symptom.isEmpty { add(.symptoms, .text(symptom)) }
        if chestPain { add(.chestPain, .flag(true), observedAt: now) }
        if shortnessOfBreath { add(.shortnessOfBreath, .flag(true), observedAt: now) }
        if let adherence { add(.adherence, .text(adherence.rawValue)) }

        guard !observations.isEmpty || !question.isEmpty || appointment.questionnaireId != nil else {
            dismiss()
            return
        }
        let redFlags = [
            chestPain ? "chest_pain" : nil,
            shortnessOfBreath ? "shortness_of_breath" : nil,
            (Int(systolic) ?? 0) >= 180 || (Int(diastolic) ?? 0) >= 120 ? "very_high_blood_pressure" : nil
        ].compactMap { $0 }
        do {
            try store.saveQuestionnaire(VisitQuestionnaire(id: id, appointmentId: appointment.id,
                patientId: appointment.patientId, submittedAt: now, chiefConcern: symptom.isEmpty ? nil : symptom,
                questionsForClinician: question.isEmpty ? nil : question, redFlags: redFlags,
                observations: observations), for: appointment.id, now: now)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct VisitInputStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(minHeight: VisitTokens.touchTarget)
            .background(VisitTokens.surface, in: RoundedRectangle(cornerRadius: VisitTokens.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: VisitTokens.controlRadius)
                    .strokeBorder(VisitTokens.controlBorder)
                    .allowsHitTesting(false)
            }
    }
}
