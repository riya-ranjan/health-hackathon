import Foundation

@main
struct CoachChecks {
    static func main() async throws {
        let language = MockCoachLanguageModel()
        let parse = { (text: String) in language.propose(from: text, answering: nil) }
        let first = parse("I walked for 20 minutes today. I took my medication. I ate oatmeal. I slept 7.5 hours. No symptoms today.")
        assert(first.capture.movementMinutes == 20)
        assert(first.capture.medication == .taken)
        assert(first.capture.nutrition == "I ate oatmeal")
        assert(first.capture.sleepHours == 7.5)
        assert(first.capture.noSymptoms && first.capture.symptoms == nil)
        assert(first.needsClarification.isEmpty)
        assert(parse("I haven't taken my medication.").capture.medication == .missed)
        assert(parse("I took my morning medication. I missed my evening medication.").needsClarification == [.medication])
        assert(parse("I might have taken my medication.").capture.medication == nil)
        assert(parse("I didn't walk for 20 minutes.").capture.movementMinutes == nil)
        assert(parse("I walked 20 to 30 minutes.").needsClarification == [.movement])
        assert(parse("I need to walk for 20 minutes.").capture.movementMinutes == nil)
        assert(parse("My blood pressure was 123 over 77.").capture.bloodPressure == CoachBloodPressure(systolic: 123, diastolic: 77))
        assert(parse("My blood pressure was 90/110.").needsClarification == [.bloodPressure])
        assert(parse("Blood pressure was 128/80 then 148/100.").needsClarification == [.bloodPressure])
        assert(parse("I walked 20 minutes yesterday.").mentionsYesterday)
        assert(parse("I felt dizzy.").capture.reviewReasons.count == 1)
        assert(parse("My blood pressure was 180/120.").capture.reviewReasons.isEmpty)
        assert(parse("My blood pressure was 182/121.").capture.reviewReasons.count == 1)
        assert(parse("My BP is usually 128/80.").capture.bloodPressure == nil)

        let booking = try JSONDecoder().decode(CoachAgentResult.self, from: Data(
            #"{"mode":"openai","toolCalls":["book_visit"]}"#.utf8
        ))
        let bookingRequest = "Thanks. Could you help me book a visit with my care team?"
        let contextual = language.propose(from: bookingRequest, answering: .nutrition)
        assert(contextual.capture.nutrition != nil)
        assert(booking.reconcile(contextual, message: bookingRequest, language: language,
                                 correcting: false).capture.topics.isEmpty)
        let conversation = try JSONDecoder().decode(CoachAgentResult.self, from: Data(
            #"{"mode":"openai","toolCalls":[]}"#.utf8
        ))
        assert(conversation.reconcile(contextual, message: bookingRequest, language: language,
                                      correcting: false).capture.topics.isEmpty)
        let bookingWithReading = "My blood pressure was 182/121. Could you help me book a visit?"
        let contextualReading = language.propose(from: bookingWithReading, answering: .nutrition)
        assert(booking.reconcile(contextualReading, message: bookingWithReading, language: language,
                                 correcting: false).capture.reviewReasons.count == 1)

        let destination = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
        let domain = "tandem.coach.test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = CoachStore(patientID: "patient-one", defaults: defaults)
        let noRecord = try store.load()
        assert(noRecord.currentEntries.isEmpty && noRecord.nextTopic() == .bloodPressure)
        let plan = CoachCarePlan(movementMinutesPerDay: 30, updatedAt: .now)
        let planned = try store.setCarePlan(plan)
        assert(planned.nextTopic() == .movement && planned.latestMovementToday() == nil)
        let original = CoachEntry(capture: first.capture)
        _ = try store.add(original)
        var correctedCapture = original.capture
        correctedCapture.movementMinutes = 25
        let corrected = CoachEntry(observedAt: original.observedAt, capture: correctedCapture, replaces: original)
        _ = try store.add(corrected)
        let record = try store.load()
        assert(record.entries.count == 2 && record.currentEntries == [corrected])
        assert(record.nextTopic() == .bloodPressure && record.latestMovementToday() == 25)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        assert(record.latestMovementToday(at: yesterday) == nil)
        let other = try CoachStore(patientID: "patient-two", defaults: defaults).load()
        assert(other.entries.isEmpty)
        let before = try CoachObservationSnapshot(patientID: "patient-one",
                                                   record: CoachRecord(entries: [original])).encoded()
        let snapshot = CoachObservationSnapshot(patientID: "patient-one", record: record)
        try await MockCoachObservationSink(directory: destination).publish(snapshot)
        let data = try Data(contentsOf: destination.appending(path: "coach_observations.json"))
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let observations = json["observations"] as! [[String: Any]]
        let exercise = observations.first { $0["category"] as? String == "exercise" }!
        let originalJSON = try JSONSerialization.jsonObject(with: before) as! [String: Any]
        let earlier = (originalJSON["observations"] as! [[String: Any]]).first { $0["category"] as? String == "exercise" }!
        assert(exercise["id"] as? String == earlier["id"] as? String)
        assert(exercise["value"] as? Int == 25 && exercise["unit"] as? String == "min")
        assert(exercise["provenance"] as? String == "patient_report" && exercise["source"] as? String == "ai_coach_mock")
        assert(exercise["confirmation_status"] as? String == "confirmed")
        assert(exercise["recorded_at"] as? String != nil && exercise["observed_at"] as? String != nil)
        assert(json["patient_id"] as? String == "patient-one" && json["summary"] as? String != nil)

        let live = CoachEntry(capture: first.capture, coachMode: "openai")
        let liveStore = CoachStore(patientID: "patient-live", defaults: defaults)
        _ = try liveStore.add(live)
        let liveData = try CoachObservationSnapshot(patientID: "patient-live", record: liveStore.load()).encoded()
        let liveJSON = try JSONSerialization.jsonObject(with: liveData) as! [String: Any]
        let liveObservations = liveJSON["observations"] as! [[String: Any]]
        assert(!liveObservations.isEmpty)
        assert(liveObservations.allSatisfy {
            $0["source"] as? String == "ai_coach_openai" && $0["provenance"] as? String == "patient_report"
        })

        if CommandLine.arguments.count == 3 {
            try generateSample(at: URL(filePath: CommandLine.arguments[2]), model: language)
        }
        print("Coach capture, correction, goal and export passed")
    }

    static func generateSample(at url: URL, model: MockCoachLanguageModel) throws {
        let scenario = [
            ("2026-11-23T18:00:00Z", "My blood pressure was 146/94. I took my medication. I walked for 10 minutes. I had oatmeal for breakfast."),
            ("2026-11-26T18:30:00Z", "I missed my medication. I slept 6 hours. Rain made it hard to get outside."),
            ("2026-11-29T18:15:00Z", "My blood pressure was 142 over 92. I walked for 20 minutes. No symptoms today. My mood was good."),
            ("2026-12-02T18:20:00Z", "My blood pressure was 184/121. I felt dizzy. I took my medication."),
            ("2026-12-05T15:30:00Z", "I walked for 25 minutes. I had yogurt and fruit for breakfast. I slept 7.5 hours. No symptoms today."),
        ]
        let iso = ISO8601DateFormatter()
        let entries = scenario.enumerated().reversed().map { index, line in
            let id = UUID(uuidString: "B03EDE30-82B6-4434-95A9-DA4987F46B0\(index)")!
            let proposal = model.propose(from: line.1, answering: nil)
            return CoachEntry(id: id, loggedAt: iso.date(from: line.0)!, capture: proposal.capture,
                              message: line.1)
        }
        let plan = CoachCarePlan(movementMinutesPerDay: 30, updatedAt: iso.date(from: scenario[0].0)!)
        let record = CoachRecord(entries: entries, carePlan: plan)
        let snapshot = CoachObservationSnapshot(patientID: "dd1b90e8-cd5d-474e-d66a-e7b4f89f8977",
                                                record: record, now: iso.date(from: scenario[4].0)!)
        try snapshot.encoded().write(to: url, options: .atomic)
    }
}
