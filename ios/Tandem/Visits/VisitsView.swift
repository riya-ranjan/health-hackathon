import SwiftUI

struct VisitsView: View {
    private enum Route: Hashable {
        case booking(UUID?)
        case confirmation(UUID, rescheduled: Bool)
        case questionnaire(UUID)
        case waitingRoom(UUID)
        case details(UUID)
        case history
    }

    let patientID: String
    var startBooking = false
    @State private var store: (any AppointmentService)?
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let store {
                    TimelineView(.everyMinute) { context in
                        home(store, now: context.date)
                    }
                } else {
                    ProgressView("Loading visits")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(VisitTokens.canvas)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                if let store {
                    destination(route, store: store)
                        .toolbarBackground(VisitTokens.canvas, for: .navigationBar)
                        .toolbarBackground(.visible, for: .navigationBar)
                        .toolbar(.hidden, for: .tabBar)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .task(id: patientID) {
            store = MockAppointmentService(patientID: patientID, export: .demo)
            path = startBooking ? [.booking(nil)] : []
        }
        .tint(VisitTokens.primary)
    }

    private func home(_ store: any AppointmentService, now: Date) -> some View {
        VisitPage {
            VisitHeading(
                title: "Virtual visits",
                subtitle: "Book a video appointment with the demo care team.",
                icon: "video"
            )
            VStack(alignment: .leading, spacing: 12) {
                VisitSectionTitle(title: "Upcoming visits")
                let upcoming = store.upcoming(at: now)
                if upcoming.isEmpty {
                    VisitCard {
                        Text("You don’t have any visits scheduled.")
                            .font(.body)
                    }
                }
                ForEach(upcoming) { appointment in
                    VisitCard {
                        VStack(alignment: .leading, spacing: 14) {
                            VisitSummary(appointment: appointment)
                            Button {
                                path.append(.waitingRoom(appointment.id))
                            } label: {
                                Label("Join video visit", systemImage: "video")
                            }
                            .buttonStyle(VisitActionStyle())
                            Button {
                                path.append(.details(appointment.id))
                            } label: {
                                Label("Manage visit", systemImage: "calendar")
                            }
                            .buttonStyle(VisitActionStyle(primary: false))
                        }
                    }
                }
            }

            Button {
                path.append(.booking(nil))
            } label: {
                Label("Schedule a visit", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(VisitActionStyle(primary: store.upcoming(at: now).isEmpty))

            Button {
                path.append(.history)
            } label: {
                Label("Visit history", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(VisitActionStyle(primary: false))

        }
    }

    @ViewBuilder
    private func destination(_ route: Route, store: any AppointmentService) -> some View {
        switch route {
        case let .booking(id):
            VisitBookingView(store: store, original: appointment(id, in: store)) { booked in
                if id == nil {
                    path = [.confirmation(booked.id, rescheduled: false)]
                } else {
                    path = [.confirmation(booked.id, rescheduled: true)]
                }
            }
        case let .confirmation(id, rescheduled):
            if let visit = appointment(id, in: store) {
                VisitConfirmationView(appointment: visit, rescheduled: rescheduled) {
                    path.append(.questionnaire(id))
                } onDone: {
                    path = []
                }
            }
        case let .questionnaire(id):
            if let visit = appointment(id, in: store) {
                VisitQuestionnaireView(store: store, appointment: visit)
            }
        case let .waitingRoom(id):
            if let visit = appointment(id, in: store) {
                VisitWaitingRoom(appointment: visit, provider: MockVideoVisitProvider())
            }
        case let .details(id):
            if let visit = appointment(id, in: store) {
                VisitDetailsView(appointment: visit, store: store) {
                    path.append(.booking(id))
                } onQuestionnaire: {
                    path.append(.questionnaire(id))
                } onCancelled: {
                    path = []
                }
            }
        case .history:
            VisitHistoryView(store: store)
        }
    }

    private func appointment(_ id: UUID?, in store: any AppointmentService) -> VisitAppointment? {
        store.appointments.first { $0.id == id }
    }
}

struct VisitPage<Content: View>: View {
    @ViewBuilder var content: Content
    @ScaledMetric(relativeTo: .body) private var bodySize = 18.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: VisitTokens.contentWidth)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
        }
        .background(VisitTokens.canvas)
        .foregroundStyle(VisitTokens.text)
        .font(.system(size: bodySize))
    }
}

struct VisitHeading: View {
    let title: String
    let subtitle: String
    var icon: String? = nil
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 32.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(VisitTokens.mutedSurface, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(VisitTokens.primary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(size: titleSize, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .foregroundStyle(VisitTokens.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct VisitSummary: View {
    let appointment: VisitAppointment

    var body: some View {
        let date = visitDateStyle(appointment.timezone)
        VStack(alignment: .leading, spacing: 8) {
            Text(status.text)
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .foregroundStyle(status.foreground)
                .background(status.background, in: Capsule())
            Text(appointment.startAt, format: date.weekday(.wide).month(.abbreviated).day().year())
                .font(.title3.weight(.semibold))
            Text(appointment.startAt, format: date.hour().minute().timeZone(.specificName(.short)))
                .fontWeight(.semibold)
            Text(appointment.clinician?.displayName ?? "Clinician not available")
                .foregroundStyle(VisitTokens.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var status: (text: String, foreground: Color, background: Color) {
        switch appointment.status {
        case .completed:
            ("Completed", VisitTokens.success, VisitTokens.successBackground)
        case .canceled:
            ("Canceled", VisitTokens.warning, VisitTokens.warningBackground)
        case .scheduled where appointment.endAt <= .now, .rescheduled where appointment.endAt <= .now:
            ("Past appointment", VisitTokens.muted, VisitTokens.mutedSurface)
        case .scheduled:
            ("Scheduled", VisitTokens.primary, VisitTokens.mutedSurface)
        case .rescheduled:
            ("Rescheduled", VisitTokens.primary, VisitTokens.mutedSurface)
        }
    }
}

func visitDateStyle(_ timezone: String) -> Date.FormatStyle {
    Date.FormatStyle(timeZone: TimeZone(identifier: timezone) ?? .current)
}

struct VisitActionStyle: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var size = 18.0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: VisitTokens.touchTarget)
            .foregroundStyle(isEnabled ? (primary ? VisitTokens.surface : VisitTokens.primary) : VisitTokens.muted)
            .background(isEnabled && primary ? (configuration.isPressed ? VisitTokens.pressed : VisitTokens.primary)
                        : (configuration.isPressed || !isEnabled ? VisitTokens.mutedSurface : VisitTokens.surface))
            .clipShape(RoundedRectangle(cornerRadius: VisitTokens.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: VisitTokens.controlRadius)
                    .strokeBorder(isEnabled && !primary ? VisitTokens.controlBorder : .clear)
            }
    }
}
