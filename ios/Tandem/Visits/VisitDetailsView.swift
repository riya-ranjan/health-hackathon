import SwiftUI

struct VisitConfirmationView: View {
    let appointment: VisitAppointment
    let rescheduled: Bool
    let onQuestionnaire: () -> Void
    let onDone: () -> Void

    var body: some View {
        VisitPage {
            VisitHeading(title: rescheduled ? "Visit rescheduled" : "Visit confirmed",
                         subtitle: "Your video appointment is on your schedule.", icon: "checkmark")
            VisitCard { VisitSummary(appointment: appointment) }
            VisitReminderControl(appointment: appointment)
            Button(appointment.questionnaireId == nil ? "Fill out pre-visit form" : "Review pre-visit form",
                   action: onQuestionnaire)
                .buttonStyle(VisitActionStyle())
            Button("Back to visits", action: onDone)
                .buttonStyle(VisitActionStyle(primary: false))
        }
        .navigationTitle("Confirmation")
    }
}

struct VisitDetailsView: View {
    let appointment: VisitAppointment
    let store: any AppointmentService
    let onReschedule: () -> Void
    let onQuestionnaire: () -> Void
    let onCancelled: () -> Void
    @State private var confirmingCancellation = false
    @State private var error: String?

    var body: some View {
        VisitPage {
            VisitHeading(title: "Manage visit", subtitle: "Change your time or prepare for your appointment.")
            VisitCard { VisitSummary(appointment: appointment) }
            VisitReminderControl(appointment: appointment)
            Button("Reschedule visit", action: onReschedule)
                .buttonStyle(VisitActionStyle())
            Button(appointment.questionnaireId == nil ? "Fill out pre-visit form" : "Review pre-visit form",
                   action: onQuestionnaire)
                .buttonStyle(VisitActionStyle(primary: false))
            Button("Cancel visit", role: .destructive) { confirmingCancellation = true }
                .buttonStyle(VisitActionStyle(primary: false))
            if let error {
                Text(error).foregroundStyle(VisitTokens.danger)
            }
        }
        .navigationTitle("Visit details")
        .confirmationDialog("Cancel this visit?", isPresented: $confirmingCancellation, titleVisibility: .visible) {
            Button("Yes, cancel visit", role: .destructive) {
                do {
                    try store.cancel(appointment.id, now: .now)
                    VisitReminders().remove(appointment.id)
                    onCancelled()
                } catch {
                    self.error = "This visit could not be canceled. Please go back and try again."
                }
            }
            Button("Keep visit", role: .cancel) {}
        } message: {
            Text("The appointment will move to your visit history.")
        }
    }
}

private struct VisitReminderControl: View {
    let appointment: VisitAppointment
    @State private var date: Date?
    @State private var updating = true
    @State private var error: String?

    var body: some View {
        VisitCard {
            VStack(alignment: .leading, spacing: 12) {
                VisitSectionTitle(title: "Appointment reminder")
                if let date {
                    Label("Reminder set", systemImage: "checkmark.circle")
                        .fontWeight(.semibold)
                        .foregroundStyle(VisitTokens.success)
                    Text(date, format: visitDateStyle(appointment.timezone)
                        .month(.abbreviated).day().hour().minute().timeZone(.specificName(.short)))
                    Button("Turn off reminder") {
                        VisitReminders().remove(appointment.id)
                        self.date = nil
                    }
                    .buttonStyle(VisitActionStyle(primary: false))
                } else {
                    Text("Get a notification on this device before your visit.")
                        .foregroundStyle(VisitTokens.muted)
                    Button {
                        updating = true
                        error = nil
                        Task {
                            defer { updating = false }
                            do {
                                date = try await VisitReminders().schedule(appointment)
                            } catch {
                                self.error = error.localizedDescription
                            }
                        }
                    } label: {
                        Label("Set a reminder", systemImage: "bell")
                    }
                    .buttonStyle(VisitActionStyle(primary: false))
                    .disabled(updating)
                }
                if let error {
                    Text(error).foregroundStyle(VisitTokens.warning)
                }
            }
        }
        .task(id: appointment.id) {
            date = await VisitReminders().reminderDate(for: appointment.id)
            updating = false
        }
    }
}

protocol VideoVisitProvider {
    func join(_ appointment: VisitAppointment) async throws -> VideoVisitConnection
}

enum VideoVisitConnection {
    case demoWaitingRoom
    case authorizedURL(URL)
}

struct MockVideoVisitProvider: VideoVisitProvider {
    func join(_ appointment: VisitAppointment) async throws -> VideoVisitConnection {
        guard appointment.isUpcoming(at: .now) else {
            throw MockAppointmentService.SaveError.missingAppointment
        }
        return .demoWaitingRoom
    }
}

struct VisitWaitingRoom: View {
    let appointment: VisitAppointment
    let provider: any VideoVisitProvider
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var connection: VideoVisitConnection?
    @State private var error: String?

    var body: some View {
        VisitPage {
            VisitHeading(title: "Video waiting room", subtitle: "You can leave the waiting room at any time.",
                         icon: "video")
            VisitCard { VisitSummary(appointment: appointment) }
            VisitCard {
                if let connection {
                    switch connection {
                    case .demoWaitingRoom:
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Demo waiting room", systemImage: "info.circle").fontWeight(.semibold)
                            Text("Demo video link, not a real telehealth connection. Your camera and microphone are not on.")
                        }
                    case .authorizedURL(let url):
                        Button("Open secure video visit") { openURL(url) }
                            .buttonStyle(VisitActionStyle())
                    }
                } else if let error {
                    Text(error).foregroundStyle(VisitTokens.danger)
                } else {
                    ProgressView("Opening video visit")
                }
            }
            Button("Leave waiting room") { dismiss() }
                .buttonStyle(VisitActionStyle(primary: false))
        }
        .navigationTitle("Video visit")
        .task {
            do {
                connection = try await provider.join(appointment)
            } catch {
                self.error = "This visit is no longer open. Go back to see your appointments."
            }
        }
    }
}

struct VisitHistoryView: View {
    let store: any AppointmentService

    var body: some View {
        TimelineView(.everyMinute) { context in
            let visits = store.history(at: context.date)
            VisitPage {
                VisitHeading(title: "Visit history", subtitle: "Past and canceled appointments.", icon: "clock")
                if visits.isEmpty {
                    VisitCard { Text("You don’t have any past visits yet.") }
                }
                ForEach(visits) { visit in
                    VisitCard { VisitSummary(appointment: visit) }
                }
            }
        }
        .navigationTitle("History")
    }
}
