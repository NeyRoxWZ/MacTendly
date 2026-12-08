import Foundation

/// Conseil du menu : un par jour, seulement parmi ceux qui ont un sens sur ce Mac.
public enum DailyTip: CaseIterable, Sendable {
    case antivirus, smartScan, screenCleaning, duplicates, updates, loginItems, storageMap, privacy

    public static func pick(date: Date = .now, calendar: Calendar = .current, antivirusInstalled: Bool, lastScan: Date?) -> DailyTip {
        let useful = allCases.filter {
            switch $0 {
            case .antivirus: !antivirusInstalled
            case .smartScan: lastScan.map { date.timeIntervalSince($0) > 7 * 86_400 } ?? true
            default: true
            }
        }
        return useful[(calendar.ordinality(of: .day, in: .era, for: date) ?? 0) % useful.count]
    }
}
