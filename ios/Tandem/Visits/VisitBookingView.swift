import SwiftUI

struct VisitBookingView: View {
    let store: any AppointmentService
    let original: VisitAppointment?
    let onBooked: (VisitAppointment) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clinician: VisitClinician
    @State private var selection: Date?
    @State private var now = Date.now
    @State private var daysShown = 2
    @State private var saving = false
    @State private var error: String?
    @State private var changedVisit: VisitAppointment?
    @State private var reminderError: String?
    private let calendar = Calendar.current

    init(store: any AppointmentService, original: VisitAppointment?, onBooked: @escaping (VisitAppointment) -> Void) {
        self.store = store
        self.original = original
        self.onBooked = onBooked
        _clinician = State(initialValue: original?.clinician ?? VisitClinician.directory[0])
    }

    var body: some View {
        let date = visitDateStyle(calendar.timeZone.identifier)
        let slots = store.availability(for: clinician, now: now, calendar: calendar)
        let days = Dictionary(grouping: slots, by: { calendar.startOfDay(for: $0) })
        let orderedDays = days.keys.sorted()
        ScrollViewReader { scroll in
            bookingPage(days: days, orderedDays: orderedDays, date: date)
                .onChange(of: daysShown) { previousCount, newCount in
                    guard newCount > previousCount, orderedDays.indices.contains(previousCount) else { return }
                    withAnimation(reduceMotion ? nil : .default) {
                        scroll.scrollTo(orderedDays[previousCount], anchor: .top)
                    }
                }
        }
    }

    private func bookingPage(days: [Date: [Date]], orderedDays: [Date], date: Date.FormatStyle) -> some View {
        VisitPage {
            VisitHeading(title: original == nil ? "Schedule a visit" : "Reschedule visit",
                         subtitle: "Choose your clinician and an available time for a 20-minute video visit.")
            VStack(alignment: .leading, spacing: 8) {
                VisitSectionTitle(title: "1. Choose a clinician")
                ForEach(VisitClinician.directory) { candidate in
                    Button {
                        clinician = candidate
                        selection = nil
                        daysShown = 2
                        error = nil
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: clinician == candidate ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(VisitTokens.primary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(candidate.displayName).font(VisitTokens.bodyStrong)
                                Text(candidate.specialty).font(VisitTokens.label).foregroundStyle(VisitTokens.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(minHeight: VisitTokens.touchTarget)
                        .background(clinician == candidate ? VisitTokens.mutedSurface : VisitTokens.surface,
                                    in: RoundedRectangle(cornerRadius: VisitTokens.controlRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: VisitTokens.controlRadius)
                                .strokeBorder(clinician == candidate ? VisitTokens.primary : VisitTokens.controlBorder)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(clinician == candidate ? [.isSelected] : [])
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                VisitSectionTitle(title: "2. Pick a time")
                Text("Times shown in \(calendar.timeZone.localizedName(for: .generic, locale: .current) ?? calendar.timeZone.identifier).")
                    .font(VisitTokens.label)
                    .foregroundStyle(VisitTokens.muted)
                if days.isEmpty {
                    VisitCard { Text("No times are available. Try another clinician.") }
                }
                ForEach(Array(orderedDays.prefix(daysShown)), id: \.self) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(day, format: date.weekday(.wide).month(.abbreviated).day())
                            .font(VisitTokens.bodyStrong)
                            .accessibilityAddTraits(.isHeader)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { times(days[day, default: []], date: date, horizontal: true) }
                            VStack(spacing: 8) { times(days[day, default: []], date: date, horizontal: false) }
                        }
                    }
                    .id(day)
                }
                if days.count > daysShown {
                    Button("Show more dates") { daysShown += 2 }
                        .buttonStyle(VisitActionStyle(primary: false))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let error {
                    Text(error).foregroundStyle(VisitTokens.danger)
                }
                Button(original == nil ? "Confirm visit" : "Confirm new time") {
                    guard let selection else { return }
                    saving = true
                    Task { await book(selection) }
                }
                .buttonStyle(VisitActionStyle())
                .disabled(selection == nil || saving)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: VisitTokens.contentWidth)
            .frame(maxWidth: .infinity)
            .background(VisitTokens.canvas)
        }
        .disabled(saving)
        .navigationTitle(original == nil ? "New visit" : "New time")
        .alert("Visit changed", isPresented: Binding(get: { reminderError != nil }, set: { _ in })) {
            Button("Continue") {
                reminderError = nil
                if let changedVisit { onBooked(changedVisit) }
            }
        } message: {
            Text(reminderError ?? "")
        }
    }

    private func times(_ slots: [Date], date: Date.FormatStyle, horizontal: Bool) -> some View {
        ForEach(slots, id: \.self) { slot in
            Button {
                selection = slot
                error = nil
            } label: {
                Text(slot, format: date.hour().minute())
                    .fixedSize(horizontal: horizontal, vertical: false)
            }
            .buttonStyle(VisitActionStyle(primary: slot == selection))
            .accessibilityAddTraits(slot == selection ? [.isSelected] : [])
        }
    }

    @MainActor
    private func book(_ selection: Date) async {
        defer { saving = false }
        let reminders = VisitReminders()
        do {
            let booked = try store.book(clinician: clinician, start: selection, replacing: original?.id,
                                        now: .now, calendar: calendar)
            if let original {
                let hadReminder = await reminders.reminderDate(for: original.id) != nil
                reminders.remove(original.id)
                if hadReminder {
                    do {
                        _ = try await reminders.schedule(booked)
                    } catch {
                        changedVisit = booked
                        reminderError = "Your visit was changed, but the reminder couldn’t be updated. Set it again from the next screen."
                        return
                    }
                }
            }
            onBooked(booked)
        } catch {
            self.selection = nil
            self.now = .now
            self.error = error.localizedDescription
        }
    }
}
