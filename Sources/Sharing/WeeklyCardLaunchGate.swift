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

    func recapYear(now: Date, timeZone: TimeZone) -> Int? {
        // Other calendars count years differently, and the stored year has to mean the same after a switch.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.dateComponents([.year, .month], from: now)
        guard let year = today.year, today.month == 1,
              defaults.integer(forKey: recapKey) < year - 1 else { return nil }
        return year - 1
    }

    func completeRecap(year: Int) {
        defaults.set(year, forKey: recapKey)
    }
}
