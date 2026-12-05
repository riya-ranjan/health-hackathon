import Foundation

struct RemoteCoachAgent: CoachLanguageModel {
    private let fallback = MockCoachLanguageModel()

    func propose(from message: String, answering topic: CoachTopic?) -> CoachProposal {
        fallback.propose(from: message, answering: topic)
    }

    func agentTurn(patientID: String, messages: [CoachAgentMessage], carePlan: CoachCarePlan?) async -> CoachAgentResult? {
        #if targetEnvironment(simulator)
        struct Turn: Encodable {
            let patientId: String
            let messages: [CoachAgentMessage]
            let movementMinutesPerDay: Int?
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8765/api/coach/agent")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("coach", forHTTPHeaderField: "X-Tandem-Demo")
        do {
            request.httpBody = try encoder.encode(Turn(patientId: patientID, messages: messages,
                                                       movementMinutesPerDay: carePlan?.movementMinutesPerDay))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let result = try decoder.decode(CoachAgentResult.self, from: data)
            return result.mode == "openai" ? result : nil
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }
}
