import Foundation

final class VisitExport {
    private let file: URL
    private let ingestURL: URL?
    private var delivery: Task<Void, Never>?

    init(file: URL, ingestURL: URL?) {
        self.file = file
        self.ingestURL = ingestURL
    }

    static var demo: VisitExport {
        let arguments = ProcessInfo.processInfo.arguments
        let setting = arguments.firstIndex(of: "-visitsIngestURL")
            .flatMap { arguments.dropFirst($0 + 1).first } ?? "http://127.0.0.1:8765/api/ingest/visits"
        let url = URL(string: setting).flatMap { url in
            ["http", "https"].contains(url.scheme ?? "") &&
                ["127.0.0.1", "localhost", "[::1]"].contains(url.host ?? "") ? url : nil
        }
        return VisitExport(file: URL.documentsDirectory.appendingPathComponent("visits.json"), ingestURL: url)
    }

    func publish(_ appointments: [VisitAppointment]) {
        guard let data = try? Self.snapshot(appointments) else { return }
        try? data.write(to: file, options: .atomic)
        guard let ingestURL else { return }
        let previous = delivery
        delivery = Task {
            await previous?.value
            var request = URLRequest(url: ingestURL, timeoutInterval: 2)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = data
            _ = try? await URLSession.shared.data(for: request)
        }
    }

    static func snapshot(_ appointments: [VisitAppointment], now: Date = .now) throws -> Data {
        let date = ISO8601DateFormatter()
        let sorted = appointments.sorted { $0.id.uuidString < $1.id.uuidString }
        let visits: [[String: Any]] = sorted.map {
            [
                "id": $0.id.uuidString,
                "patientId": $0.patientId,
                "providerId": $0.providerId,
                "startAt": date.string(from: $0.startAt),
                "endAt": date.string(from: $0.endAt),
                "timezone": $0.timezone,
                "status": $0.status.rawValue,
                "visitType": $0.visitType,
                "reason": $0.reason,
                "questionnaireId": $0.questionnaireId.map { $0.uuidString as Any } ?? NSNull(),
                "joinUrl": $0.joinUrl.map { $0.absoluteString as Any } ?? NSNull(),
                "createdAt": date.string(from: $0.createdAt),
                "updatedAt": date.string(from: $0.updatedAt)
            ]
        }
        let forms = sorted.compactMap(\.questionnaire)
        let questionnaires: [[String: Any]] = forms.map { form in
            var record: [String: Any] = [
                "id": form.id.uuidString,
                "appointmentId": form.appointmentId.uuidString,
                "patientId": form.patientId,
                "submittedAt": date.string(from: form.submittedAt),
                "redFlags": form.redFlags,
                "observationIds": form.observations.map { $0.id.uuidString }
            ]
            record["chiefConcern"] = form.chiefConcern
            record["questionsForClinician"] = form.questionsForClinician
            return record
        }
        let observations: [[String: Any]] = forms.flatMap(\.observations).map { item in
            var metric = item.metric.rawValue
            let value: Any
            switch item.metric {
            case .chestPain:
                metric = "symptom"
                value = "Chest pain"
            case .shortnessOfBreath:
                metric = "symptom"
                value = "Shortness of breath"
            default:
                switch item.value {
                case .number(let number): value = number
                case .text(let text): value = text
                case .flag(let flag): value = flag
                }
            }
            var record: [String: Any] = [
                "id": item.id.uuidString,
                "patientId": item.patientId,
                "metric": metric,
                "value": value,
                "unit": item.unit.map { $0 as Any } ?? NSNull(),
                "recordedAt": date.string(from: item.recordedAt),
                "source": item.source.rawValue,
                "confirmationStatus": item.confirmationStatus.rawValue,
                "context": item.context,
                "messageRef": item.messageRef.uuidString
            ]
            record["observedAt"] = item.observedAt.map { date.string(from: $0) }
            return record
        }
        let providers = VisitClinician.directory.map {
            ["id": $0.id, "name": $0.name, "credentials": $0.credentials, "specialty": $0.specialty]
        }
        return try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1, "generatedAt": date.string(from: now), "source": "tandem-ios-mock",
            "providers": providers, "appointments": visits, "questionnaires": questionnaires,
            "observations": observations
        ], options: [.prettyPrinted, .sortedKeys])
    }
}
