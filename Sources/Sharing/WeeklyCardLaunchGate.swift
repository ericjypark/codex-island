import Foundation

struct WeeklyCardLaunchGate {
    let defaults: UserDefaults
    private let versionKey = "WeeklyCard.lastLaunchVersion"
    private let pendingKey = "WeeklyCard.pendingLaunchVersion"
    private let recapKey = "WeeklyCard.lastRecapYear"

    func prepare(version: String, existingInstallation: Bool) -> Bool {
        guard !version.isEmpty else { return false }
        let previous = defaults.string(forKey: versionKey)
        let upgraded = previous.map { version.compare($0, options: .numeric) == .orderedDescending }
            ?? existingInstallation
        if previous == nil || upgraded {
            defaults.set(version, forKey: versionKey)
            if upgraded { defaults.set(version, forKey: pendingKey) }
        }
        return isPending(version: version)
    }

    func isPending(version: String) -> Bool {
        defaults.string(forKey: pendingKey) == version
    }

    func complete(version: String) {
        if isPending(version: version) { defaults.removeObject(forKey: pendingKey) }
    }

    func cardOpened(version: String, now: Date, calendar: Calendar) {
        // Opening the studio satisfies a weekly prompt. Only the island can present the recap invitation.
        guard recapYear(now: now, calendar: calendar) == nil else { return }
        complete(version: version)
    }

    func recapYear(now: Date, calendar: Calendar) -> Int? {
        let today = calendar.gregorian.dateComponents([.year, .month], from: now)
        // Keep the launch invitation for people who install 0.5.0 after January.
        guard let year = today.year, today.month == 1 || (year == 2027 && isPending(version: "0.5.0")),
              defaults.integer(forKey: recapKey) < year - 1 else { return nil }
        return year - 1
    }

    func completeRecap(year: Int) {
        defaults.set(year, forKey: recapKey)
    }
}
