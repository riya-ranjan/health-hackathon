import Foundation
import SwiftUI

/// A patient account.
///
/// THIS IS A LOCAL DEMO ACCOUNT. There is no server, no password, and no real
/// authentication. It exists so the patient side has a realistic entry flow and
/// so the app knows whose record to show. It is stored in UserDefaults on this
/// device and nothing leaves the phone.
///
/// That is stated on screen too, not just here. An account screen that looks
/// like a real sign-in while storing credentials in the clear would teach the
/// wrong habit even in a demo, so this one collects no password at all.
struct Account: Codable, Equatable {
    var fullName: String
    var email: String
    var birthDate: String          // yyyy-MM-dd
    var linkedPatientId: String?   // which record in the panel this account reads
    var createdAt: Date

    var firstName: String {
        fullName.split(separator: " ").first.map(String.init) ?? fullName
    }
}

@Observable
final class AccountStore {
    private static let key = "tandem.account.v1"

    private(set) var account: Account?

    var isSignedIn: Bool { account != nil }

    init() {
        let args = ProcessInfo.processInfo.arguments

        // `-signout` always starts at the welcome screen, so the entry flow can
        // be shown on demand without deleting the app.
        if args.contains("-signout") {
            UserDefaults.standard.removeObject(forKey: Self.key)
            return
        }

        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(Account.self, from: data) {
            account = decoded
            return
        }

        // `-signedin` seeds a demo account so a walkthrough does not have to
        // type an email on a simulator keyboard. It only ever runs when no real
        // account exists, and the record it links to is synthetic.
        if args.contains("-signedin") {
            useDemoAccount()
        }
    }

    /// Validation is deliberately light but real: the fields a care team would
    /// need to match someone to a record.
    enum SignUpError: LocalizedError {
        case missingName, badEmail, badBirthDate

        var errorDescription: String? {
            switch self {
            case .missingName:   return "Enter your full name."
            case .badEmail:      return "Enter an email address like name@example.com."
            case .badBirthDate:  return "Enter your date of birth as YYYY-MM-DD."
            }
        }
    }

    func create(fullName: String, email: String, birthDate: String,
                linkedPatientId: String?) throws {
        let name = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        guard name.contains(" "), name.count >= 3 else { throw SignUpError.missingName }
        guard Self.looksLikeEmail(mail) else { throw SignUpError.badEmail }
        guard Self.isPlausibleBirthDate(birthDate) else { throw SignUpError.badBirthDate }

        let new = Account(fullName: name, email: mail, birthDate: birthDate,
                          linkedPatientId: linkedPatientId, createdAt: Date())
        save(new)
    }

    /// The account the `-signedin` launch flag seeds, also reachable from the
    /// welcome screen so a walkthrough never has to type on a simulator.
    func useDemoAccount() {
        save(Account(fullName: "Jimmy Jefferson Friesen",
                     email: "jimmy@example.com",
                     birthDate: "1966-04-12",
                     linkedPatientId: nil,
                     createdAt: Date()))
    }

    func link(patientId: String) {
        guard var a = account else { return }
        a.linkedPatientId = patientId
        save(a)
    }

    func signOut() {
        UserDefaults.standard.removeObject(forKey: Self.key)
        account = nil
    }

    private func save(_ a: Account) {
        account = a
        if let data = try? JSONEncoder().encode(a) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    // MARK: - Validation

    static func looksLikeEmail(_ s: String) -> Bool {
        // Deliberately permissive: one @, something either side, a dot in the
        // domain. Stricter patterns reject valid addresses.
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
            && !s.contains(" ")
    }

    static func isPlausibleBirthDate(_ s: String) -> Bool {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        guard let d = f.date(from: s) else { return false }
        let age = Calendar.current.dateComponents([.year], from: d, to: Date()).year ?? -1
        return (0...120).contains(age)
    }
}
