import Foundation

@main
struct VisitStoreTests {
    private let now = Date(timeIntervalSince1970: 1_796_474_400)

    private func testBookingRejectsProviderAndPatientConflictsAcrossStoreInstances() throws {
        let suite = "visit-tests-\(UUID())"
        let defaults = try unwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let patient = MockAppointmentService(patientID: "A", defaults: defaults, now: now)
        let stale = MockAppointmentService(patientID: "A", defaults: defaults, now: now)
        let someoneElse = MockAppointmentService(patientID: "B", defaults: defaults, now: now)
        let chen = VisitClinician.directory[0], ellis = VisitClinician.directory[1]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try unwrap(TimeZone(identifier: "America/New_York"))
        let chenSlots = patient.availability(for: chen, now: now, calendar: calendar)
        let ellisSlots = patient.availability(for: ellis, now: now, calendar: calendar)
        let slot = try unwrap(chenSlots.first(where: ellisSlots.contains))
        try patient.book(clinician: chen, start: slot, replacing: nil, now: now, calendar: calendar)

        try expectUnavailable { try stale.book(clinician: ellis, start: slot, replacing: nil, now: now, calendar: calendar) }
        try expectUnavailable { try someoneElse.book(clinician: chen, start: slot, replacing: nil, now: now, calendar: calendar) }
        try expect(!someoneElse.availability(for: chen, now: now, calendar: calendar).contains(slot))
    }

    private func testQuestionnaireSurvivesRescheduleAndCancellationExportsHistory() throws {
        let suite = "visit-tests-\(UUID())"
        let defaults = try unwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = MockAppointmentService(patientID: "A", defaults: defaults, now: now,
                                           export: VisitExport(file: file, ingestURL: nil))
        let calendar = Calendar.current
        let clinician = VisitClinician.directory[0]
        let slots = store.availability(for: clinician, now: now, calendar: calendar)
        let visit = try store.book(clinician: clinician, start: try unwrap(slots.first), replacing: nil,
                                   now: now, calendar: calendar)
        let formID = UUID()
        let form = VisitQuestionnaire(id: formID, appointmentId: visit.id, patientId: "A", submittedAt: now,
                                     chiefConcern: nil, questionsForClinician: "Discuss my home readings",
                                     redFlags: [], observations: [
            VisitObservation(id: UUID(), patientId: "A", metric: .systolic, value: .number(142), unit: "mmHg",
                             observedAt: nil, recordedAt: now, messageRef: formID)
        ])
        try store.saveQuestionnaire(form, for: visit.id, now: now)
        let moved = try store.book(clinician: clinician, start: try unwrap(slots.dropFirst().first),
                                   replacing: visit.id, now: now, calendar: calendar)
        try expect(moved.status == .rescheduled)
        try expect(moved.questionnaire == form)
        try expect(moved.id == visit.id)
        try expect(store.availability(for: clinician, now: now, calendar: calendar).contains(visit.startAt))
        try store.cancel(visit.id, now: now)

        let reopened = MockAppointmentService(patientID: "A", defaults: defaults, now: now)
        try expect(reopened.history(at: now).first(where: { $0.id == visit.id })?.status == .canceled)
        let json = try unwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        try expect(json["schemaVersion"] as? Int == 1)
        let appointments = try unwrap(json["appointments"] as? [[String: Any]])
        let canceled = try unwrap(appointments.first(where: { $0["id"] as? String == visit.id.uuidString }))
        try expect(canceled["status"] as? String == "cancelled")
        try expect(canceled["questionnaireId"] as? String == formID.uuidString)
        try expect(canceled["joinUrl"] is NSNull)
        let observations = try unwrap(json["observations"] as? [[String: Any]])
        try expect(observations.first?["source"] as? String == "patient_report")
        try expect(observations.first?["value"] as? Int == 142)
        try expect(observations.first?["observedAt"] == nil)
    }

    private struct TestFailure: Error {
        let line: UInt
    }

    private func unwrap<T>(_ value: T?, line: UInt = #line) throws -> T {
        guard let value else { throw TestFailure(line: line) }
        return value
    }

    private func expect(_ condition: Bool, line: UInt = #line) throws {
        guard condition else { throw TestFailure(line: line) }
    }

    private func expectUnavailable(_ book: () throws -> VisitAppointment, line: UInt = #line) throws {
        do {
            _ = try book()
            throw TestFailure(line: line)
        } catch MockAppointmentService.SaveError.unavailable {}
    }

    static func main() {
        let tests = Self()
        do {
            try tests.testBookingRejectsProviderAndPatientConflictsAcrossStoreInstances()
            print("PASS: provider and patient double booking rejected")
            try tests.testQuestionnaireSurvivesRescheduleAndCancellationExportsHistory()
            print("PASS: questionnaire, rescheduling, cancellation, and JSON export")
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }
}
