import Foundation
import Observation

struct VisitClinician: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let credentials: String
    let specialty: String
    var displayName: String { "\(name), \(credentials)" }

    static let directory = [
        Self(id: "chen", name: "Dr. Maya Chen", credentials: "MD", specialty: "Primary care"),
        Self(id: "ellis", name: "Jordan Ellis", credentials: "NP", specialty: "Chronic care")
    ]
}

struct VisitQuestionnaire: Codable, Identifiable, Equatable {
    enum Adherence: String, Codable, CaseIterable {
        case noMissedDoses = "No missed doses"
        case missedDoses = "Missed one or more doses"
        case notTaking = "Not taking this medication"
        case unsure = "Not sure"
    }

    let id: UUID
    let appointmentId: UUID
    let patientId: String
    let submittedAt: Date
    let chiefConcern: String?
    let questionsForClinician: String?
    let redFlags: [String]
    let observations: [VisitObservation]
}

struct VisitObservation: Codable, Identifiable, Equatable {
    enum Metric: String, Codable {
        case systolic = "bp_systolic"
        case diastolic = "bp_diastolic"
        case symptoms = "symptom"
        case chestPain = "chest_pain"
        case shortnessOfBreath = "shortness_of_breath"
        case adherence = "med_adherence"
    }

    enum Value: Codable, Equatable {
        case number(Int), text(String), flag(Bool)

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let number = try? value.decode(Int.self) { self = .number(number) }
            else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
            else { self = .text(try value.decode(String.self)) }
        }

        func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case .number(let number): try value.encode(number)
            case .text(let string): try value.encode(string)
            case .flag(let flag): try value.encode(flag)
            }
        }
    }

    enum Source: String, Codable { case patientReport = "patient_report" }
    enum Confirmation: String, Codable { case confirmed }

    let id: UUID
    let patientId: String
    let metric: Metric
    let value: Value
    let unit: String?
    let observedAt: Date?
    let recordedAt: Date
    let messageRef: UUID
    var context = "pre_visit_questionnaire"
    var source = Source.patientReport
    var confirmationStatus = Confirmation.confirmed
}

struct VisitAppointment: Codable, Identifiable, Equatable {
    enum Status: String, Codable {
        case scheduled, rescheduled, completed
        case canceled = "cancelled"

        var isActive: Bool { self == .scheduled || self == .rescheduled }
    }

    static let duration: TimeInterval = 20 * 60

    let id: UUID
    let patientId: String
    var providerId: String
    var startAt: Date
    var endAt: Date
    var timezone: String
    var status: Status = .scheduled
    var visitType = "video"
    var reason = "Virtual care visit"
    var joinUrl = URL(string: "tandem-demo://waiting-room")
    let createdAt: Date
    var updatedAt: Date
    var questionnaireId: UUID?
    var questionnaire: VisitQuestionnaire?

    var clinician: VisitClinician? { VisitClinician.directory.first { $0.id == providerId } }

    func isUpcoming(at now: Date) -> Bool {
        status.isActive && endAt > now
    }
}

protocol AppointmentService: AnyObject {
    var appointments: [VisitAppointment] { get }
    func availability(for clinician: VisitClinician, now: Date, calendar: Calendar) -> [Date]
    func book(clinician: VisitClinician, start: Date, replacing id: UUID?, now: Date, calendar: Calendar) throws -> VisitAppointment
    func cancel(_ id: UUID, now: Date) throws
    func saveQuestionnaire(_ questionnaire: VisitQuestionnaire, for id: UUID, now: Date) throws
}

extension AppointmentService {
    func upcoming(at now: Date) -> [VisitAppointment] {
        appointments.filter { $0.isUpcoming(at: now) }.sorted { $0.startAt < $1.startAt }
    }

    func history(at now: Date) -> [VisitAppointment] {
        appointments.filter { !$0.isUpcoming(at: now) }.sorted { $0.startAt > $1.startAt }
    }
}

@Observable
final class MockAppointmentService: AppointmentService {
    private static let writeLock = NSLock()
    private(set) var appointments: [VisitAppointment]
    private let patientID: String
    private let defaults: UserDefaults
    private let export: VisitExport?

    enum SaveError: LocalizedError {
        case unavailable, missingAppointment, saveFailed

        var errorDescription: String? {
            switch self {
            case .unavailable: return "That time is no longer available. Please pick another time."
            case .missingAppointment: return "This visit can no longer be changed."
            case .saveFailed: return "Your changes couldn’t be saved. Please try again."
            }
        }
    }

    init(patientID: String, defaults: UserDefaults = .standard, now: Date = .now, export: VisitExport? = nil) {
        self.patientID = patientID
        self.defaults = defaults
        self.export = export
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        if let saved = try? Self.read(patientID: patientID, defaults: defaults) {
            appointments = saved
            if defaults.data(forKey: Self.key(patientID)) == nil {
                let existing = (try? Self.allPatients(defaults: defaults)) ?? []
                try? persist(Self.demoAppointments(patientID: patientID, now: now, existing: existing))
            } else if let allPatients = try? Self.allPatients(defaults: defaults) {
                export?.publish(allPatients)
            }
        } else {
            appointments = []
        }
    }

    static func read(patientID: String, defaults: UserDefaults = .standard) throws -> [VisitAppointment] {
        guard let data = defaults.data(forKey: key(patientID)) else { return [] }
        return try JSONDecoder().decode([VisitAppointment].self, from: data)
    }

    func availability(
        for clinician: VisitClinician, now: Date, calendar: Calendar
    ) -> [Date] {
        guard VisitClinician.directory.contains(clinician),
              let allPatients = try? Self.allPatients(defaults: defaults) else { return [] }
        return (1...14).flatMap { offset -> [Date] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  !calendar.isDateInWeekend(day) else { return [] }
            let hours = clinician.id == VisitClinician.directory[0].id ? [9, 11, 14] : [10, 11, 15]
            return hours.compactMap { hour in
                calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
            }
        }.filter { start in
            guard start > now else { return false }
            let end = start.addingTimeInterval(VisitAppointment.duration)
            return !appointments.contains {
                $0.status.isActive && $0.startAt < end && start < $0.endAt
            } && !allPatients.contains {
                $0.providerId == clinician.id && $0.status.isActive &&
                    $0.startAt < end && start < $0.endAt
            }
        }
    }

    @discardableResult
    func book(
        clinician: VisitClinician, start: Date, replacing id: UUID?, now: Date, calendar: Calendar
    ) throws -> VisitAppointment {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        appointments = try Self.read(patientID: patientID, defaults: defaults)
        let end = start.addingTimeInterval(VisitAppointment.duration)
        guard availability(for: clinician, now: now, calendar: calendar).contains(start) else {
            throw SaveError.unavailable
        }
        var updated = appointments
        let appointment: VisitAppointment
        if let id {
            let index = try upcomingIndex(id, now: now)
            updated[index].providerId = clinician.id
            updated[index].startAt = start
            updated[index].endAt = end
            updated[index].timezone = calendar.timeZone.identifier
            updated[index].status = .rescheduled
            updated[index].updatedAt = now
            appointment = updated[index]
        } else {
            appointment = VisitAppointment(
                id: UUID(), patientId: patientID, providerId: clinician.id,
                startAt: start, endAt: end, timezone: calendar.timeZone.identifier,
                createdAt: now, updatedAt: now
            )
            updated.append(appointment)
        }
        try persist(updated)
        return appointment
    }

    func cancel(_ id: UUID, now: Date = .now) throws {
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        appointments = try Self.read(patientID: patientID, defaults: defaults)
        let index = try upcomingIndex(id, now: now)
        var updated = appointments
        updated[index].status = .canceled
        updated[index].joinUrl = nil
        updated[index].updatedAt = now
        try persist(updated)
    }

    func saveQuestionnaire(_ questionnaire: VisitQuestionnaire, for id: UUID, now: Date = .now) throws {
        guard questionnaire.appointmentId == id, questionnaire.patientId == patientID,
              questionnaire.observations.allSatisfy({ $0.patientId == patientID && $0.messageRef == questionnaire.id }) else {
            throw SaveError.saveFailed
        }
        Self.writeLock.lock()
        defer { Self.writeLock.unlock() }
        appointments = try Self.read(patientID: patientID, defaults: defaults)
        let index = try upcomingIndex(id, now: now)
        var updated = appointments
        updated[index].questionnaireId = questionnaire.id
        updated[index].questionnaire = questionnaire
        updated[index].updatedAt = now
        try persist(updated)
    }

    private func upcomingIndex(_ id: UUID, now: Date) throws -> Int {
        guard let index = appointments.firstIndex(where: { $0.id == id && $0.isUpcoming(at: now) }) else {
            throw SaveError.missingAppointment
        }
        return index
    }

    private func persist(_ updated: [VisitAppointment]) throws {
        do {
            defaults.set(try JSONEncoder().encode(updated), forKey: Self.key(patientID))
        } catch {
            throw SaveError.saveFailed
        }
        appointments = updated
        if let allPatients = try? Self.allPatients(defaults: defaults) {
            export?.publish(allPatients)
        }
    }

    private static let keyPrefix = "tandem.demo.visits.v1."
    private static func key(_ patientID: String) -> String { keyPrefix + patientID }

    private static func allPatients(defaults: UserDefaults) throws -> [VisitAppointment] {
        try defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(keyPrefix) }
            .flatMap { key in
                try read(patientID: String(key.dropFirst(keyPrefix.count)), defaults: defaults)
            }
    }

    private static func demoAppointments(patientID: String, now: Date, existing: [VisitAppointment]) -> [VisitAppointment] {
        let calendar = Calendar.current
        let clinician = VisitClinician.directory[0]
        let past = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        let upcoming = (1...7).lazy.compactMap { offset -> Date? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  !calendar.isDateInWeekend(day) else { return nil }
            return calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day)
        }.first { start in
            let end = start.addingTimeInterval(VisitAppointment.duration)
            return !existing.contains {
                $0.providerId == clinician.id && $0.status.isActive && $0.startAt < end && start < $0.endAt
            }
        }
        var seeded = [
            VisitAppointment(id: UUID(), patientId: patientID, providerId: clinician.id,
                             startAt: past, endAt: past.addingTimeInterval(VisitAppointment.duration),
                             timezone: calendar.timeZone.identifier, status: .completed, joinUrl: nil,
                             createdAt: past, updatedAt: past)
        ]
        if let upcoming {
            seeded.append(VisitAppointment(id: UUID(), patientId: patientID, providerId: clinician.id,
                                           startAt: upcoming, endAt: upcoming.addingTimeInterval(VisitAppointment.duration),
                                           timezone: calendar.timeZone.identifier, createdAt: now, updatedAt: now))
        }
        return seeded
    }
}
