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
        VStack(alignment: .leading, spacing: 0) {
            Spacer()

            Text("Tandem")
                .font(Theme.serif(44, .semibold))
                .foregroundStyle(Theme.ink)
            Text("Your care, in plain language.")
                .font(Theme.serif(19))
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)

            Spacer()

            VStack(alignment: .leading, spacing: 11) {
                Button("Create an account") { creating = true }
                    .buttonStyle(PrimaryButtonStyle())

                // There is no server, so there is nothing to sign in against.
                // Rather than a sign-in button that quietly opens sign-up, this
                // says what it does: load the prepared demo account.
                Button("Use the demo account") { store.useDemoAccount() }
                    .buttonStyle(SecondaryButtonStyle())
            }

            Text("Demo account. Held on this phone, never sent anywhere. "
                 + "There is no sign-in because there is no server.")
                .font(Theme.label(11, .regular))
                .foregroundStyle(Theme.muted)
                .padding(.top, 14)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.ground)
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
                VStack(alignment: .leading, spacing: 20) {
                    Text("Create your account")
                        .font(Theme.serif(27, .semibold))
                        .foregroundStyle(Theme.ink)

                    Panel {
                        VStack(alignment: .leading, spacing: 16) {
                            field("Full name", text: $name, focused: .name,
                                  hint: "Jimmy Friesen", content: .name)
                            Divider().overlay(Theme.hairline)
                            field("Email", text: $email, focused: .email,
                                  hint: "name@example.com", content: .emailAddress,
                                  keyboard: .emailAddress)
                            Divider().overlay(Theme.hairline)
                            field("Date of birth", text: $birthDate, focused: .dob,
                                  hint: "1966-04-12", content: .birthdate,
                                  keyboard: .numbersAndPunctuation)
                        }
                    }

                    if let problem {
                        Text(problem)
                            .font(Theme.label(12, .regular))
                            .foregroundStyle(Theme.persimmon)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button("Continue", action: submit)
                        .buttonStyle(PrimaryButtonStyle())

                    VStack(alignment: .leading, spacing: 7) {
                        Divider().overlay(Theme.hairline)
                        DataRow(key: "Password", value: "Not used")
                        DataRow(key: "Stored", value: "On this phone only")
                        DataRow(key: "Records", value: "Synthetic")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Theme.muted)
                }
            }
        }
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, focused: Field,
                       hint: String, content: UITextContentType,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(Theme.label(11, .semibold))
                .tracking(0.6)
                .foregroundStyle(Theme.muted)
            TextField(hint, text: text)
                .font(Theme.serif(18))
                .foregroundStyle(Theme.ink)
                .textContentType(content)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(focused == .email ? .never : .words)
                .focused($focus, equals: focused)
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
                VStack(alignment: .leading, spacing: 20) {
                    Text("Account")
                        .font(Theme.serif(27, .semibold))
                        .foregroundStyle(Theme.ink)

                    Panel {
                        VStack(alignment: .leading, spacing: 9) {
                            DataRow(key: "Name", value: store.account?.fullName ?? "—")
                            DataRow(key: "Email", value: store.account?.email ?? "—")
                            DataRow(key: "Date of birth", value: store.account?.birthDate ?? "—")
                            Divider().overlay(Theme.hairline)
                            DataRow(key: "Linked record", value: patient.name)
                            DataRow(key: "Record type", value: "Synthetic")
                        }
                    }

                    Button("Sign out") {
                        store.signOut()
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundStyle(Theme.ink)
                }
            }
        }
    }
}
