import Foundation
import UserNotifications

@MainActor
struct VisitReminders {
    private let center = UNUserNotificationCenter.current()

    enum ReminderError: LocalizedError {
        case permissionDenied, tooLate

        var errorDescription: String? {
            switch self {
            case .permissionDenied: return "Allow Tandem notifications in Settings to get visit reminders."
            case .tooLate: return "This visit starts too soon to set a reminder."
            }
        }
    }

    func reminderDate(for id: UUID) async -> Date? {
        let requests = await center.pendingNotificationRequests()
        return (requests.first { $0.identifier == key(id) }?.trigger as? UNTimeIntervalNotificationTrigger)?
            .nextTriggerDate()
    }

    func schedule(_ appointment: VisitAppointment) async throws -> Date {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw ReminderError.permissionDenied
        }
        let untilVisit = appointment.startAt.timeIntervalSinceNow
        guard let leadTime = [3600.0, 300.0].first(where: { $0 < untilVisit }) else {
            throw ReminderError.tooLate
        }
        let interval = untilVisit - leadTime
        let content = UNMutableNotificationContent()
        content.title = "Virtual visit reminder"
        content.body = "Open Tandem and select Visits to see your appointment."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try await center.add(UNNotificationRequest(identifier: key(appointment.id), content: content, trigger: trigger))
        return appointment.startAt.addingTimeInterval(-leadTime)
    }

    func remove(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [key(id)])
        center.removeDeliveredNotifications(withIdentifiers: [key(id)])
    }

    private func key(_ id: UUID) -> String { "tandem.visit.\(id.uuidString)" }
}
