import Foundation

struct CoachObservationSnapshot: Encodable {
    struct Observation: Encodable {
        enum Value: Encodable {
            case number(Double)
            case text(String)

            func encode(to encoder: Encoder) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case .number(let value): try container.encode(value)
                case .text(let value): try container.encode(value)
                }
            }
        }

        let id: String
        let recordedAt: Date
        let observedAt: Date
        let category: String
        let value: Value?
        let value2: Int?
        let unit: String?
        let text: String?
        let flag: String
        let source: String
        let provenance = "patient_report"
        let confirmationStatus = "confirmed"
    }

    struct Goal: Encodable {
        let category = "exercise"
        let target: Int
        let progress: Int?
    }

    struct Escalation: Encodable {
        let recordedAt: Date
        let reason: String
        let source: String
    }

    let patientId: String
    let generatedAt: Date
    let observations: [Observation]
    let goals: [Goal]
    let escalations: [Escalation]
    let summary: String?

    init(patientID: String, record: CoachRecord, now: Date = .now) {
        patientId = patientID
        generatedAt = now
        observations = record.currentEntries.flatMap(Self.observations(for:))
        goals = record.carePlan.map {
            [Goal(target: $0.movementMinutesPerDay, progress: record.latestMovementToday(at: now))]
        } ?? []
        escalations = record.currentEntries.flatMap { entry in
            entry.reviewReasons.map {
                Escalation(recordedAt: entry.loggedAt, reason: $0,
                           source: entry.requestedReview ? "patient_report" : entry.coachSource)
            }
        }
        let count = record.currentEntries.filter { !$0.capture.topics.isEmpty }.count
        let topics = CoachTopic.allCases.filter { topic in
            record.currentEntries.contains { $0.capture.detail(for: topic) != nil }
        }.map(\.rawValue)
        summary = count == 0 ? nil
            : "\(count) patient-confirmed check-ins covering \(topics.joined(separator: ", ")). Patient-reported; clinician review required."
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    private static func observations(for entry: CoachEntry) -> [Observation] {
        let capture = entry.capture
        return capture.topics.map { topic in
            let category: String
            var value: Observation.Value?
            var value2: Int?
            var unit: String?
            var text: String?
            var flag = "none"
            switch topic {
            case .bloodPressure:
                category = "blood_pressure"
                if let bloodPressure = capture.bloodPressure {
                    value = .number(Double(bloodPressure.systolic))
                    value2 = bloodPressure.diastolic
                    unit = "mmHg"
                    if bloodPressure.needsReview { flag = "escalate" }
                }
            case .medication:
                category = "medication_adherence"
                if let medication = capture.medication {
                    value = .text(medication == .taken ? "taken" : "missed")
                    if medication == .missed { flag = "watch" }
                }
            case .movement:
                category = "exercise"
                value = capture.movementMinutes.map { .number(Double($0)) }
                unit = "min"
            case .nutrition:
                category = "nutrition"
                text = capture.nutrition
            case .sleep:
                category = "sleep"
                value = capture.sleepHours.map { .number($0) }
                unit = "hr"
            case .symptoms:
                category = "symptom"
                text = capture.detail(for: .symptoms)
                if capture.symptoms != nil { flag = "escalate" }
            case .mood:
                category = "mood"
                text = capture.mood
            case .barriers:
                category = "other"
                text = capture.barriers
            }
            return Observation(id: "\(entry.observationGroupID.uuidString)-\(category)", recordedAt: entry.loggedAt,
                               observedAt: entry.observedAt, category: category, value: value,
                               value2: value2, unit: unit, text: text, flag: flag, source: entry.coachSource)
        }
    }
}

protocol CoachObservationSink {
    func publish(_ snapshot: CoachObservationSnapshot) async throws
}

struct MockCoachObservationSink: CoachObservationSink {
    var directory = URL.documentsDirectory

    func publish(_ snapshot: CoachObservationSnapshot) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try snapshot.encoded().write(to: directory.appendingPathComponent("coach_observations.json"),
                                     options: [.atomic, .completeFileProtection])
    }
}

struct HTTPCoachObservationSink: CoachObservationSink {
    let baseURL: URL

    func publish(_ snapshot: CoachObservationSnapshot) async throws {
        var request = URLRequest(url: baseURL.appending(path: "api/ingest/coach"), timeoutInterval: 3)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try snapshot.encoded()
        let (body, response) = try await URLSession.shared.data(for: request)
        struct Acknowledgement: Decodable { let ok: Bool }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              try JSONDecoder().decode(Acknowledgement.self, from: body).ok else {
            throw URLError(.badServerResponse)
        }
    }
}

struct DemoCoachObservationSink: CoachObservationSink {
    func publish(_ snapshot: CoachObservationSnapshot) async throws {
        try await MockCoachObservationSink().publish(snapshot)
        #if targetEnvironment(simulator)
        let endpoint = URL(string: "http://127.0.0.1:8765")!
        try? await HTTPCoachObservationSink(baseURL: endpoint).publish(snapshot)
        #endif
    }
}
