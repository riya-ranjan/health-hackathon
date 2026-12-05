import Foundation

struct CoachProposal {
    var capture: CoachCapture
    var needsClarification: [CoachTopic]
    var mentionsYesterday: Bool
}

protocol CoachLanguageModel {
    func propose(from message: String, answering topic: CoachTopic?) -> CoachProposal
    func agentTurn(patientID: String, messages: [CoachAgentMessage], carePlan: CoachCarePlan?) async -> CoachAgentResult?
}

extension CoachLanguageModel {
    func agentTurn(patientID: String, messages: [CoachAgentMessage], carePlan: CoachCarePlan?) async -> CoachAgentResult? {
        nil
    }
}

struct CoachAgentMessage: Encodable {
    let role: String
    let content: String
}

struct CoachAgentResult: Decodable {
    struct Observation: Decodable {
        let category: String
        let text: String
        let value: Double?
    }

    let mode: String
    let reply: String?
    let toolCalls: [String]?
    let proposedObservations: [Observation]?

    func reconcile(_ local: CoachProposal, message: String, language: any CoachLanguageModel,
                   correcting: Bool) -> CoachProposal {
        let tools = Set(toolCalls ?? [])
        var proposal = !correcting && !tools.contains("log_reading")
            ? language.propose(from: message, answering: nil)
            : local
        appendUnambiguousDetails(to: &proposal)
        return proposal
    }

    private func appendUnambiguousDetails(to proposal: inout CoachProposal) {
        let unclear = Set(proposal.needsClarification)
        for observation in proposedObservations ?? [] {
            switch observation.category {
            case "exercise" where proposal.capture.movementMinutes == nil && !unclear.contains(.movement):
                if let value = observation.value, (0...1440).contains(value) {
                    proposal.capture.movementMinutes = Int(exactly: value)
                }
            case "sleep" where proposal.capture.sleepHours == nil && !unclear.contains(.sleep):
                if let value = observation.value, (0...24).contains(value) { proposal.capture.sleepHours = value }
            case "nutrition" where proposal.capture.nutrition == nil:
                proposal.capture.nutrition = observation.text
            case "mood" where proposal.capture.mood == nil:
                proposal.capture.mood = observation.text
            case "other" where proposal.capture.barriers == nil:
                proposal.capture.barriers = observation.text
            default: break
            }
        }
    }
}

struct MockCoachLanguageModel: CoachLanguageModel {
    func propose(from message: String, answering topic: CoachTopic?) -> CoachProposal {
        var capture = CoachCapture()
        var unclear: [CoachTopic] = []
        let lower = message.lowercased()
        var clauses = message.components(separatedBy: try! NSRegularExpression(
            pattern: #"[;\n!?]+|(?<!\d)\.|\.(?!\d)"#
        ))
        if clauses.isEmpty { clauses = [message] }

        let pressures = matches(#"(?<![\d/])(\d{2,3})\s*(?:/|\bover\b)\s*(\d{2,3})(?![\d/])"#, in: lower)
        if pressures.count == 1, let sys = Int(pressures[0][0]), let dia = Int(pressures[0][1]),
           (60...260).contains(sys), (30...160).contains(dia), sys > dia,
           !has(#"\b(?:usually|target|goal|might be|maybe|didn't|didn’t)\b"#, in: lower) {
            capture.bloodPressure = CoachBloodPressure(systolic: sys, diastolic: dia)
        } else if !pressures.isEmpty || has(#"\b(?:bp|blood pressure|cuff)\b"#, in: lower) {
            unclear.append(.bloodPressure)
        }

        let meds = #"(?:meds?|medicines?|medications?|pills?|tablets?|dose)"#
        let notTaken = #"\b(?:did not|didn't|didn’t|haven't|haven’t|have not|not yet|never)\s+(?:taken?|had)\b"#
        let missed = has(#"\b(?:missed|skipped|forgot)\b[^.!?;\n]{0,36}\b"# + meds + #"\b"#, in: lower)
            || has(notTaken + #"[^.!?;\n]{0,36}\b"# + meds + #"\b"#, in: lower)
            || (topic == .medication && has(#"^(?:no|not yet|missed|skipped)[.! ]*$"#, in: lower))
        let affirmative = lower.replacingOccurrences(of: notTaken, with: "", options: .regularExpression)
        let taken = has(#"\b(?:took|taken)\b[^.!?;\n]{0,30}\b"# + meds + #"\b"#, in: affirmative)
            || (topic == .medication && has(#"^(?:yes|taken|i did)[.! ]*$"#, in: lower))
        if missed && taken {
            unclear.append(.medication)
        } else if missed {
            capture.medication = .missed
        } else if taken && !has(#"\b(?:almost|might have|think i|not sure|maybe|will|already forgot if)\b"#, in: lower) {
            capture.medication = .taken
        } else if has(#"\b"# + meds + #"\b"#, in: lower) {
            unclear.append(.medication)
        }

        let activity = #"(?:walk(?:ed|ing)?|exercis(?:e|ed|ing)|mov(?:e|ed|ement)|swam|swimming|bik(?:ed|ing)|cycl(?:ed|ing)|workout|active|jogg(?:ed|ing)|ran)"#
        let activityClauses = clauses.filter { has(#"\b"# + activity + #"\b"#, in: $0) }
        let movementSource = (topic == .movement && !has(#"\b(?:sleep|slept|nap)\b"#, in: lower))
            ? lower : activityClauses.joined(separator: "; ")
        let minutes = matches(#"(?<![\d.-])(\d{1,4})\s*(?:minutes?|mins?)\b"#, in: movementSource)
        if minutes.count == 1, let value = Int(minutes[0][0]), (0...1440).contains(value),
           !has(#"\b(?:did not|didn't|didn’t|haven’t|haven't|will|plan to|need to|want to|going to|maybe|between)\b|\d\s*(?:[-–]|to)\s*\d"#, in: movementSource) {
            capture.movementMinutes = value
        } else if topic == .movement,
                  has(#"^(?:0|none|no movement|no exercise)[.! ]*$"#, in: lower) {
            capture.movementMinutes = 0
        } else if !activityClauses.isEmpty || !minutes.isEmpty {
            unclear.append(.movement)
        }

        let sleepClauses = clauses.filter { has(#"\b(?:sleep|slept)\b"#, in: $0) }
        let sleepSource = (topic == .sleep && sleepClauses.isEmpty) ? lower : sleepClauses.joined(separator: "; ")
        let hours = matches(#"(?<![\d.-])(\d{1,2}(?:\.\d+)?)\s*(?:hours?|hrs?)\b"#, in: sleepSource)
        if hours.count == 1, let value = Double(hours[0][0]), (0...24).contains(value),
           !has(#"\b(?:did not|didn't|didn’t|will|plan to|want to|maybe|between)\b|\d\s*(?:[-–]|to)\s*\d"#, in: sleepSource) {
            capture.sleepHours = value
        } else if !sleepClauses.isEmpty || !hours.isEmpty {
            unclear.append(.sleep)
        }

        var food = clauses.filter { has(#"\b(?:ate|eating|breakfast|lunch|dinner|snack|meals?|food|nutrition|drank)\b"#, in: $0) }
        if food.isEmpty, topic == .nutrition, capture.topics.isEmpty, unclear.isEmpty,
           !has(#"\b(?:felt|feeling|symptoms?)\b"#, in: lower) {
            food = [message]
        }
        if !food.isEmpty { capture.nutrition = food.joined(separator: "; ") }

        let symptomWords = #"\b(?:chest (?:pain|pressure|tightness)|shortness of breath|short of breath|breathless(?:ness)?|trouble breathing|dizz(?:y|iness)|lightheaded(?:ness)?|headaches?|faint(?:ed|ing)?|weakness|numbness|blurred vision|vision changes?|trouble speaking|swelling|nausea|pain|cough(?:ing)?|symptoms?)\b"#
        let symptomClauses = clauses.filter { has(symptomWords, in: $0) }
        let noSymptoms = has(#"\b(?:no symptoms|no issues|feel(?:ing)? (?:fine|well)|nothing to report)\b"#, in: lower)
        let positives = symptomClauses.filter {
            !has(#"^(?:no|i (?:have|had) no) (?:symptoms|chest pain|headache|dizziness|shortness of breath)(?: today| now)?$"#, in: $0)
        }
        if !positives.isEmpty {
            capture.symptoms = positives.joined(separator: "; ")
        } else if noSymptoms || (!symptomClauses.isEmpty && positives.isEmpty)
                    || (topic == .symptoms && has(#"^(?:no|none)[.! ]*$"#, in: lower)) {
            capture.noSymptoms = true
        } else if topic == .symptoms, capture.topics.isEmpty, unclear.isEmpty {
            capture.symptoms = message
        }

        let moodClauses = clauses.filter { has(#"\b(?:mood|felt down|feeling down|felt anxious|feeling anxious)\b"#, in: $0) }
        if !moodClauses.isEmpty {
            capture.mood = moodClauses.joined(separator: "; ")
        } else if topic == .mood && capture.topics.isEmpty && unclear.isEmpty {
            capture.mood = message
        }

        let barrierClauses = clauses.filter {
            has(#"\b(?:barriers?|got in the way|made it hard|could not|couldn't|couldn’t|because)\b"#, in: $0)
        }
        if !barrierClauses.isEmpty {
            capture.barriers = barrierClauses.joined(separator: "; ")
        } else if topic == .barriers, capture.topics.isEmpty, unclear.isEmpty {
            capture.barriers = message
        }

        return CoachProposal(capture: capture, needsClarification: unclear,
                             mentionsYesterday: has(#"\byesterday\b"#, in: lower))
    }

    private func has(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func matches(_ pattern: String, in text: String) -> [[String]] {
        let expression = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }
}

private extension String {
    func components(separatedBy expression: NSRegularExpression) -> [String] {
        var start = startIndex
        var fragments: [String] = []
        for match in expression.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let range = Range(match.range, in: self) else { continue }
            fragments.append(String(self[start..<range.lowerBound]))
            start = range.upperBound
        }
        fragments.append(String(self[start...]))
        return fragments.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
