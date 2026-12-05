import SwiftUI

/// The entry flow: welcome, create an account, pick the record to link.
///
/// Three screens, no password, and a standing notice that this is a demo
/// account held on the device.

struct WelcomeView: View {
    let store: AccountStore
    let payload: Payload
    @State private var creating = false

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: CoachTokens.space6) {
                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: CoachTokens.space2) {
                        Text("Tandem")
                            .font(CoachTokens.page)
                            .accessibilityAddTraits(.isHeader)
                        Text("Your care, in plain language.")
                            .font(CoachTokens.patientBody)
                            .foregroundStyle(CoachTokens.muted)
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: CoachTokens.space3) {
                        Button("Create an account") { creating = true }
                            .buttonStyle(CoachButtonStyle())

                        // There is no server, so there is nothing to sign in against.
                        // Rather than a sign-in button that quietly opens sign-up, this
                        // says what it does: load the prepared demo account.
                        Button("Use the demo account") { store.useDemoAccount() }
                            .buttonStyle(CoachButtonStyle(primary: false))

                        Text("Demo account. Held on this phone, never sent anywhere. "
                             + "There is no sign-in because there is no server.")
                            .font(CoachTokens.label)
                            .foregroundStyle(CoachTokens.muted)
                    }
                }
                .padding(CoachTokens.space6)
                .frame(maxWidth: CoachTokens.patientWidth, minHeight: geometry.size.height, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(CoachTokens.text)
        .background(CoachTokens.canvas.ignoresSafeArea())
        .sheet(isPresented: $creating) {
            SignUpView(store: store, payload: payload)
        }
    }
}

struct SignUpView: View {
    let store: AccountStore
    let payload: Payload
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var email = ""
    @State private var birthDate = ""
    @State private var problem: String?
    @FocusState private var focus: Field?

    private enum Field { case name, email, dob }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CoachTokens.space6) {
                    Text("Create your account")
                        .font(CoachTokens.page)
                        .accessibilityAddTraits(.isHeader)

                    CoachCard {
                        VStack(alignment: .leading, spacing: CoachTokens.space4) {
                            field("Full name", text: $name, focused: .name,
                                  hint: "Jimmy Friesen", content: .name)
                            field("Email", text: $email, focused: .email,
                                  hint: "name@example.com", content: .emailAddress,
                                  keyboard: .emailAddress)
                            field("Date of birth", text: $birthDate, focused: .dob,
                                  hint: "1966-04-12", content: .birthdate,
                                  keyboard: .numbersAndPunctuation)
                        }
                    }

                    if let problem {
                        Text(problem)
                            .font(CoachTokens.patientBody)
                            .foregroundStyle(CoachTokens.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(CoachTokens.space3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoachTokens.dangerBackground,
                                        in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
                    }

                    Button("Continue", action: submit)
                        .buttonStyle(CoachButtonStyle())

                    VStack(alignment: .leading, spacing: CoachTokens.space2) {
                        Divider().overlay(CoachTokens.border)
                        PatientDetailRow(key: "Password", value: "Not used")
                        PatientDetailRow(key: "Stored", value: "On this phone only")
                        PatientDetailRow(key: "Records", value: "Synthetic")
                    }
                }
                .padding(CoachTokens.space6)
                .frame(maxWidth: CoachTokens.patientWidth)
                .frame(maxWidth: .infinity)
            }
            .background(CoachTokens.canvas.ignoresSafeArea())
            .toolbarBackground(CoachTokens.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Text("Cancel")
                            .frame(minWidth: CoachTokens.patientTarget, minHeight: CoachTokens.patientTarget)
                    }
                }
            }
        }
        .foregroundStyle(CoachTokens.text)
        .tint(CoachTokens.primary)
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, focused: Field,
                       hint: String, content: UITextContentType,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: CoachTokens.space2) {
            Text(label)
                .font(CoachTokens.label.weight(.semibold))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(hint).foregroundStyle(CoachTokens.muted))
                .font(CoachTokens.patientBody)
                .accessibilityLabel(label)
                .textContentType(content)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(focused == .email ? .never : .words)
                .focused($focus, equals: focused)
                .padding(.horizontal, CoachTokens.space3)
                .padding(.vertical, CoachTokens.space2)
                .frame(minHeight: CoachTokens.patientTarget)
                .background(CoachTokens.surface, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: CoachTokens.controlRadius)
                        .strokeBorder(focus == focused ? CoachTokens.primary : CoachTokens.controlBorder,
                                      lineWidth: focus == focused ? 2 : 1)
                        .allowsHitTesting(false)
                }
        }
    }

    private func submit() {
        do {
            // Link to the record whose name matches, if there is one; otherwise
            // the top of the worklist, so the demo always has something to show.
            let match = payload.patients.values.first {
                $0.name.compare(name.trimmingCharacters(in: .whitespaces),
                                options: .caseInsensitive) == .orderedSame
            }
            let linked = match?.id ?? payload.worklist.first?.patientId
            try store.create(fullName: name, email: email,
                             birthDate: birthDate, linkedPatientId: linked)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Shown from the Today screen so an account can be dropped mid-demo.
struct AccountSheet: View {
    let store: AccountStore
    let patient: Patient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CoachTokens.space6) {
                    Text("Account")
                        .font(CoachTokens.page)
                        .accessibilityAddTraits(.isHeader)

                    CoachCard {
                        VStack(alignment: .leading, spacing: CoachTokens.space2) {
                            PatientDetailRow(key: "Name", value: store.account?.fullName ?? "—")
                            PatientDetailRow(key: "Email", value: store.account?.email ?? "—")
                            PatientDetailRow(key: "Date of birth", value: store.account?.birthDate ?? "—")
                            Divider().overlay(CoachTokens.border)
                            PatientDetailRow(key: "Linked record", value: patient.name)
                            PatientDetailRow(key: "Record type", value: "Synthetic")
                        }
                    }

                    Button("Sign out") {
                        store.signOut()
                        dismiss()
                    }
                    .buttonStyle(CoachButtonStyle(primary: false))
                }
                .padding(CoachTokens.space6)
                .frame(maxWidth: CoachTokens.patientWidth)
                .frame(maxWidth: .infinity)
            }
            .background(CoachTokens.canvas.ignoresSafeArea())
            .toolbarBackground(CoachTokens.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .frame(minWidth: CoachTokens.patientTarget, minHeight: CoachTokens.patientTarget)
                    }
                }
            }
        }
        .foregroundStyle(CoachTokens.text)
        .tint(CoachTokens.primary)
    }
}

struct PatientDetailRow: View {
    let key: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: CoachTokens.space3) {
                label.fixedSize()
                Spacer(minLength: 0)
                Text(value).fixedSize()
            }
            VStack(alignment: .leading, spacing: CoachTokens.space1) {
                label
                Text(value)
            }
        }
        .font(CoachTokens.patientBody)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(key).foregroundStyle(CoachTokens.muted)
    }
}
