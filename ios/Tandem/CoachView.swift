import SwiftUI

struct CoachView: View {
    let patient: Patient
    var language: any CoachLanguageModel = RemoteCoachAgent()
    var sink: any CoachObservationSink = DemoCoachObservationSink()

    @State private var record = CoachRecord()
    @State private var messages: [Message] = []
    @State private var topic: CoachTopic?
    @State private var skipped: Set<CoachTopic> = []
    @State private var draft = ""
    @State private var pending: Pending?
    @State private var replacing: CoachEntry?
    @State private var resultMessage: String?
    @State private var showProgress = false
    @State private var showReview = false
    @State private var showBooking = false
    @State private var thinking = false
    @State private var usingChatGPT = false
    @State private var publishTask: Task<Void, Never>?
    @FocusState private var composerFocused: Bool
    private let chatGPTLabel = "AI draft (ChatGPT), not a clinician"

    private struct Message: Identifiable {
        let id = UUID()
        let text: String
        var fromPatient = false
        var toolCalls: [String] = []
        var fromChatGPT = false
    }

    private struct Pending {
        let proposal: CoachProposal
        let message: String
        var date: Date
    }

    private var store: CoachStore { CoachStore(patientID: patient.id) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(CoachTokens.border)
            conversation
            Divider().overlay(CoachTokens.border)
            composer
        }
        .foregroundStyle(CoachTokens.text)
        .background(CoachTokens.canvas.ignoresSafeArea())
        .tint(CoachTokens.primary)
        .environment(\.colorScheme, .light)
        .onAppear(perform: start)
        .sheet(isPresented: $showProgress) {
            CoachProgressView(patientID: patient.id, correction: beginCorrection)
        }
        .sheet(isPresented: $showBooking) {
            VisitsView(patientID: patient.id, startBooking: true)
        }
        .confirmationDialog("Request a care-team review?", isPresented: $showReview,
                            titleVisibility: .visible) {
            Button("Save demo review request", action: requestReview)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This adds a request to the demo visit brief. It does not contact anyone. For urgent help, call 911.")
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: CoachTokens.space3) {
                title
                Spacer()
                progressButton
            }
            VStack(alignment: .leading, spacing: CoachTokens.space2) {
                title
                progressButton
            }
        }
        .frame(maxWidth: CoachTokens.patientWidth)
        .padding(.horizontal, CoachTokens.space4)
        .padding(.vertical, CoachTokens.space2)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space1) {
            Text("Health coach")
                .font(CoachTokens.page)
                .accessibilityAddTraits(.isHeader)
            Text(usingChatGPT ? chatGPTLabel : "Demo AI — not a clinician")
                .font(CoachTokens.label.weight(.medium))
                .foregroundStyle(CoachTokens.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var progressButton: some View {
        Button {
            composerFocused = false
            showProgress = true
        } label: {
            Label("Progress", systemImage: "chart.bar")
                .font(CoachTokens.label.weight(.semibold))
                .padding(.horizontal, CoachTokens.space3)
                .frame(minHeight: CoachTokens.patientTarget)
                .background(CoachTokens.surfaceMuted, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: CoachTokens.space3) {
                    safetyNotice
                    ForEach(messages) { message in
                        bubble(message)
                    }
                    if thinking {
                        ProgressView("Coach is working…")
                    } else if let pending {
                        confirmation(pending)
                    } else if let topic, replacing == nil {
                        quickReplies(topic)
                    }
                    if let resultMessage {
                        Text(resultMessage)
                            .font(CoachTokens.label)
                            .foregroundStyle(CoachTokens.warning)
                    }
                    Color.clear.frame(height: 1).id("latest")
                }
                .frame(maxWidth: CoachTokens.patientWidth)
                .padding(CoachTokens.space4)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { oldCount, _ in
                if oldCount > 0 { proxy.scrollTo("latest", anchor: .bottom) }
            }
            .onChange(of: pending != nil) { _, hasPending in
                if hasPending { proxy.scrollTo("latest", anchor: .bottom) }
            }
        }
    }

    private var safetyNotice: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space2) {
            Label("Not monitored for emergencies", systemImage: "info.circle")
                .font(CoachTokens.label.weight(.semibold))
                .foregroundStyle(CoachTokens.warning)
            Text("Use sample information only. For urgent symptoms such as chest pain or trouble breathing, call 911. Do not wait for a reply here.")
                .font(CoachTokens.label)
                .foregroundStyle(CoachTokens.text)
            Button("Request care-team review") {
                composerFocused = false
                showReview = true
            }
            .font(CoachTokens.label.weight(.semibold))
            .frame(minHeight: CoachTokens.patientTarget, alignment: .leading)
        }
        .padding(CoachTokens.space3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CoachTokens.warningBackground, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
    }

    private func bubble(_ message: Message) -> some View {
        VStack(alignment: .leading, spacing: CoachTokens.space1) {
            Text(message.fromPatient ? "You" : (message.fromChatGPT ? chatGPTLabel : "Demo AI"))
                .font(CoachTokens.label.weight(.semibold))
                .foregroundStyle(CoachTokens.muted)
            Text(message.text)
                .font(CoachTokens.patientBody)
            if !message.toolCalls.isEmpty {
                Text("Used tool: \(message.toolCalls.joined(separator: ", "))")
                    .font(CoachTokens.label)
                    .foregroundStyle(CoachTokens.muted)
            }
            if message.toolCalls.contains("book_visit") {
                Button("Open visit booking") { showBooking = true }
                    .buttonStyle(CoachButtonStyle(primary: false))
            }
            if message.toolCalls.contains("request_clinician_review") {
                Button("Request care-team review") { showReview = true }
                    .buttonStyle(CoachButtonStyle(primary: false))
            }
        }
        .padding(CoachTokens.space3)
        .background(message.fromPatient ? CoachTokens.surface : CoachTokens.surfaceMuted,
                    in: RoundedRectangle(cornerRadius: CoachTokens.cardRadius))
        .frame(maxWidth: .infinity, alignment: message.fromPatient ? .trailing : .leading)
        .accessibilityElement(children: message.toolCalls.isEmpty ? .combine : .contain)
    }

    private func quickReplies(_ topic: CoachTopic) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CoachTokens.space2) { replyButtons(topic) }
            VStack(spacing: CoachTokens.space2) { replyButtons(topic) }
        }
    }

    @ViewBuilder private func replyButtons(_ topic: CoachTopic) -> some View {
        Button("Try an example") {
            draft = topic.example
        }
        .buttonStyle(CoachButtonStyle(primary: false))
        .disabled(!draft.isEmpty)
        Button("Skip for now", action: skip)
            .buttonStyle(CoachButtonStyle(primary: false))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: CoachTokens.space2) {
            if let replacing {
                HStack {
                    Text("Correcting \(replacing.observedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(CoachTokens.label.weight(.semibold))
                    Spacer()
                    Button("Cancel", action: cancelCorrection)
                        .frame(minHeight: CoachTokens.patientTarget)
                }
            }
            if pending == nil && !thinking {
                HStack {
                    Text("Your message").font(CoachTokens.label.weight(.semibold))
                    Spacer()
                    if replacing == nil {
                        Menu {
                            ForEach(CoachTopic.allCases) { choice in
                                Button(choice.rawValue) { ask(about: choice) }
                            }
                        } label: {
                            Label("Choose topic", systemImage: "list.bullet")
                                .font(CoachTokens.label.weight(.semibold))
                                .frame(minHeight: CoachTokens.patientTarget)
                        }
                    }
                }
                HStack(alignment: .bottom, spacing: CoachTokens.space2) {
                    TextField("Type your reply", text: $draft, axis: .vertical)
                        .accessibilityLabel("Your message")
                        .font(CoachTokens.patientBody)
                        .lineLimit(1...3)
                        .padding(.horizontal, CoachTokens.space3)
                        .frame(minHeight: CoachTokens.patientTarget)
                        .background(CoachTokens.surface, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
                        .overlay {
                            RoundedRectangle(cornerRadius: CoachTokens.controlRadius)
                                .strokeBorder(composerFocused ? CoachTokens.primary : CoachTokens.controlBorder,
                                              lineWidth: composerFocused ? 2 : 1)
                        }
                        .focused($composerFocused)
                    Button("Send", action: send)
                        .buttonStyle(CoachButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(maxWidth: CoachTokens.patientWidth)
        .padding(.horizontal, CoachTokens.space4)
        .padding(.vertical, pending == nil || replacing != nil ? CoachTokens.space2 : 0)
        .background(CoachTokens.canvas)
    }

    private func confirmation(_ pending: Pending) -> some View {
        CoachCard {
            VStack(alignment: .leading, spacing: CoachTokens.space3) {
                Text("Check what I found")
                    .font(CoachTokens.section)
                    .accessibilityAddTraits(.isHeader)
                Text("Only these details will be saved as your report.")
                    .font(CoachTokens.label)
                    .foregroundStyle(CoachTokens.muted)
                CoachMetricsView(capture: pending.proposal.capture)
                DatePicker("Reported for", selection: Binding(
                    get: { self.pending?.date ?? pending.date },
                    set: { self.pending?.date = $0 }
                ), in: ...Date.now, displayedComponents: .date)
                .font(CoachTokens.label)
                if !pending.proposal.needsClarification.isEmpty {
                    Text("Not clear yet: \(pending.proposal.needsClarification.map(\.rawValue).joined(separator: ", ")). Edit to include them.")
                        .font(CoachTokens.label)
                        .foregroundStyle(CoachTokens.warning)
                }
                Button("Confirm and save", action: confirm)
                    .buttonStyle(CoachButtonStyle())
                Button("Edit message", action: editPending)
                    .buttonStyle(CoachButtonStyle(primary: false))
            }
        }
    }

    private func start() {
        do {
            record = try store.load()
        } catch {
            resultMessage = "Your saved check-ins couldn’t be loaded."
        }
        do {
            if let plan = try MockCoachCarePlanSource().load(for: patient.id), plan != record.carePlan {
                record = try store.setCarePlan(plan)
                publish()
            } else if messages.isEmpty && !record.entries.isEmpty {
                publish()
            }
        } catch {
            resultMessage = "Your demo care plan couldn’t be loaded."
        }
        guard messages.isEmpty else { return }
        let firstName = patient.name.split(separator: " ").first.map(String.init) ?? "there"
        let greeting = "Hi, \(firstName). Let’s check in. You can answer in your own words or skip a question."
        let plan = record.carePlan.map { " Your care plan lists \($0.movementMinutesPerDay) minutes of movement a day." } ?? ""
        let bpPrompt = patient.trends.systolic.isEmpty ? "" : " Your record has past blood pressure readings. Here you can add readings from home."
        messages.append(Message(text: greeting + (plan.isEmpty ? bpPrompt : plan)))
        askNext()
    }

    private func ask(about choice: CoachTopic?) {
        topic = choice
        let text = choice?.question ?? "That’s it for today’s check-in. You can still add something or open Progress to see your reports."
        messages.append(Message(text: text))
    }

    private func askNext() {
        ask(about: record.nextTopic(skipping: skipped))
    }

    private func skip() {
        if let topic { skipped.insert(topic) }
        askNext()
    }

    private func send() {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !thinking else { return }
        composerFocused = false
        resultMessage = nil
        let correctionTopics = replacing?.capture.topics
        let context = correctionTopics.map { $0.count == 1 ? $0.first : nil } ?? topic
        let local = language.propose(from: message, answering: context)
        let turns = messages.suffix(5).map {
            CoachAgentMessage(role: $0.fromPatient ? "user" : "assistant", content: String($0.text.prefix(1000)))
        } + [CoachAgentMessage(role: "user", content: String(message.prefix(1000)))]
        messages.append(Message(text: message, fromPatient: true))
        thinking = true
        Task {
            let result = await language.agentTurn(patientID: patient.id, messages: turns, carePlan: record.carePlan)
            let proposal = result?.reconcile(local, message: message, language: language,
                                             correcting: correctionTopics != nil) ?? local
            usingChatGPT = result != nil
            thinking = false
            handleProposal(proposal, result: result, message: message, correctionTopics: correctionTopics)
        }
    }

    private func handleProposal(_ proposal: CoachProposal, result: CoachAgentResult?, message: String,
                                correctionTopics: [CoachTopic]?) {
        if let correctionTopics, Set(correctionTopics) != Set(proposal.capture.topics) {
            resultMessage = "Keep the same topics when correcting this check-in. Log new topics separately."
            return
        }
        if let result, let reply = result.reply {
            messages.append(Message(text: reply, toolCalls: result.toolCalls ?? [], fromChatGPT: true))
        }
        guard !proposal.capture.topics.isEmpty else {
            if result != nil, proposal.needsClarification.isEmpty {
                draft = ""
                return
            }
            let next = proposal.needsClarification.first ?? topic
            let help = next.map { "I couldn’t pick out a detail to save. Try a short reply like “\($0.example),” or choose a topic." }
                ?? "I couldn’t pick out a detail to save. Choose a topic to try again."
            messages.append(Message(text: help))
            return
        }
        draft = ""
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        pending = Pending(proposal: proposal, message: message,
                          date: replacing?.observedAt ?? (proposal.mentionsYesterday ? yesterday : nil) ?? .now)
        AccessibilityNotification.Announcement("Check the captured details before saving.").post()
    }

    private func editPending() {
        guard let pending else { return }
        draft = pending.message
        self.pending = nil
        composerFocused = true
    }

    private func confirm() {
        guard let pending else { return }
        let entry = CoachEntry(observedAt: pending.date, capture: pending.proposal.capture,
                               replaces: replacing, message: pending.message)
        guard save(entry) else { return }
        self.pending = nil
        replacing = nil
        messages.append(Message(text: "Saved as your report. To have a clinician look at it, use the demo review request. This chat does not give medical advice."))
        AccessibilityNotification.Announcement("Check-in saved.").post()
        askNext()
    }

    private func beginCorrection(_ entry: CoachEntry) {
        showProgress = false
        pending = nil
        replacing = entry
        draft = entry.message ?? ""
    }

    private func cancelCorrection() {
        replacing = nil
        draft = ""
        pending = nil
    }

    private func requestReview() {
        guard save(CoachEntry(capture: CoachCapture(), requestedReview: true)) else { return }
        messages.append(Message(text: "Demo review request saved. No clinician was contacted. If you need urgent help, call 911."))
    }

    private func save(_ entry: CoachEntry) -> Bool {
        do {
            record = try store.add(entry)
            resultMessage = nil
            publish()
            return true
        } catch {
            resultMessage = "Couldn’t save your report. Your draft is still here; please try again."
            return false
        }
    }

    private func publish() {
        let snapshot = CoachObservationSnapshot(patientID: patient.id, record: record)
        let previous = publishTask
        publishTask = Task {
            await previous?.value
            do {
                try await sink.publish(snapshot)
            } catch {
                resultMessage = "Saved on this phone, but the demo visit-brief export couldn’t be created."
            }
        }
    }
}
