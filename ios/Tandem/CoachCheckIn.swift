import Foundation

enum CoachTopic: String, CaseIterable, Identifiable {
    case bloodPressure = "Blood pressure"
    case medication = "Medication"
    case movement = "Movement"
    case nutrition = "Food"
    case sleep = "Sleep"
    case symptoms = "Symptoms"
    case mood = "Mood"
    case barriers = "Barriers"

    var id: String { rawValue }

    var question: String {
        switch self {
        case .bloodPressure: return "Do you have a home blood pressure reading to log?"
        case .medication: return "Were you able to take your medication as planned today?"
        case .movement: return "How many minutes of movement have you had in total today?"
        case .nutrition: return "What did you eat today?"
        case .sleep: return "About how many hours did you sleep last night?"
        case .symptoms: return "How are you feeling? Any symptoms to note?"
        case .mood: return "How has your mood been today?"
        case .barriers: return "Was anything in the way of following your plan?"
        }
    }

    var example: String {
        switch self {
        case .bloodPressure: return "My blood pressure was 128 over 82"
        case .medication: return "I took my medication today"
        case .movement: return "I walked for 20 minutes today"
        case .nutrition: return "I had oatmeal and berries for breakfast"
        case .sleep: return "I slept 7 hours last night"
        case .symptoms: return "No symptoms today"
        case .mood: return "My mood has been good today"
        case .barriers: return "Rain made it hard to get outside"
        }
    }
}

struct CoachBloodPressure: Codable, Equatable {
    let systolic: Int
    let diastolic: Int

    var display: String { "\(systolic)/\(diastolic) mmHg" }
    var needsReview: Bool { systolic > 180 || diastolic > 120 }
}

enum CoachMedication: String, Codable {
    case taken = "Taken as reported"
    case missed = "Missed or not yet taken"
}

struct CoachCapture: Codable, Equatable {
    var bloodPressure: CoachBloodPressure?
    var medication: CoachMedication?
    var movementMinutes: Int?
    var nutrition: String?
    var sleepHours: Double?
    var symptoms: String?
    var noSymptoms = false
    var mood: String?
    var barriers: String?

    func detail(for topic: CoachTopic) -> String? {
        switch topic {
        case .bloodPressure: return bloodPressure?.display
        case .medication: return medication?.rawValue
        case .movement: return movementMinutes.map { "\($0) min" }
        case .nutrition: return nutrition
        case .sleep: return sleepHours.map { "\($0.formatted(.number)) hr" }
        case .symptoms: return symptoms ?? (noSymptoms ? "None reported" : nil)
        case .mood: return mood
        case .barriers: return barriers
        }
    }

    var topics: [CoachTopic] { CoachTopic.allCases.filter { detail(for: $0) != nil } }

    var reviewReasons: [String] {
        var reasons: [String] = []
        if bloodPressure?.needsReview == true {
            reasons.append("Home BP above the AHA review threshold (>180 systolic or >120 diastolic).")
        }
        if symptoms != nil {
            reasons.append("Patient described symptoms.")
        }
        return reasons
    }
}

struct CoachEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let loggedAt: Date
    let observedAt: Date
    let capture: CoachCapture
    let requestedReview: Bool
    let source: String
    let supersedes: UUID?
    let observationGroupID: UUID
    let message: String?
    let coachMode: String?

    init(id: UUID = UUID(), loggedAt: Date = .now, observedAt: Date? = nil,
         capture: CoachCapture, requestedReview: Bool = false, replaces: CoachEntry? = nil,
         message: String? = nil, coachMode: String? = nil) {
        self.id = id
        self.loggedAt = loggedAt
        self.observedAt = observedAt ?? loggedAt
        self.capture = capture
        self.requestedReview = requestedReview
        self.source = "patient_report"
        self.supersedes = replaces?.id
        self.observationGroupID = replaces?.observationGroupID ?? id
        self.message = message
        self.coachMode = coachMode
    }

    var coachSource: String { coachMode == "openai" ? "ai_coach_openai" : "ai_coach_mock" }

    var reviewReasons: [String] {
        capture.reviewReasons + (requestedReview ? ["Patient requested a care-team review."] : [])
    }
}

struct CoachCarePlan: Codable, Equatable {
    let movementMinutesPerDay: Int
    let updatedAt: Date
}

struct MockCoachCarePlanSource {
    var directory = URL.documentsDirectory

    private struct ApprovedPlan: Decodable {
        let patientId: String
        let clinicianApproved: Bool
        let movementMinutesPerDay: Int
        let updatedAt: Date
    }

    func load(for patientID: String) throws -> CoachCarePlan? {
        let file = directory.appendingPathComponent("coach_care_plan.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let plan = try decoder.decode(ApprovedPlan.self, from: Data(contentsOf: file))
        guard plan.patientId == patientID, plan.clinicianApproved,
              (1...1440).contains(plan.movementMinutesPerDay) else { return nil }
        return CoachCarePlan(movementMinutesPerDay: plan.movementMinutesPerDay, updatedAt: plan.updatedAt)
    }
}

struct CoachRecord: Codable, Equatable {
    var entries: [CoachEntry] = []
    var carePlan: CoachCarePlan?

    var currentEntries: [CoachEntry] {
        let replaced = Set(entries.compactMap(\.supersedes))
        return entries.filter { !replaced.contains($0.id) }
    }

    func today(at now: Date = .now, calendar: Calendar = .current) -> [CoachEntry] {
        currentEntries.filter { calendar.isDate($0.observedAt, inSameDayAs: now) }
    }

    func latestMovementToday(at now: Date = .now, calendar: Calendar = .current) -> Int? {
        today(at: now, calendar: calendar).compactMap(\.capture.movementMinutes).first
    }

    func nextTopic(at now: Date = .now, skipping: Set<CoachTopic> = []) -> CoachTopic? {
        let logged = Set(today(at: now).flatMap(\.capture.topics))
        var order = CoachTopic.allCases
        if carePlan != nil {
            order.removeAll { $0 == .movement }
            order.insert(.movement, at: 0)
        }
        return order.first { !logged.contains($0) && !skipping.contains($0) }
    }
}

protocol CoachRecordReading {
    func load() throws -> CoachRecord
}

struct CoachStore: CoachRecordReading {
    let patientID: String
    var defaults: UserDefaults = .standard

    private var key: String { "tandem.coach.v1.\(patientID)" }

    func load() throws -> CoachRecord {
        guard let data = defaults.data(forKey: key) else { return CoachRecord() }
        return try JSONDecoder().decode(CoachRecord.self, from: data)
    }

    func add(_ entry: CoachEntry) throws -> CoachRecord {
        var record = try load()
        record.entries.insert(entry, at: 0)
        try save(record)
        return record
    }

    func setCarePlan(_ plan: CoachCarePlan) throws -> CoachRecord {
        var record = try load()
        record.carePlan = plan
        try save(record)
        return record
    }

    private func save(_ record: CoachRecord) throws {
        defaults.set(try JSONEncoder().encode(record), forKey: key)
    }
}
