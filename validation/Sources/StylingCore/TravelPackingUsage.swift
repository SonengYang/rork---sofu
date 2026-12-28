import Foundation

enum TravelPackingRequirement: String, Codable, Hashable, Sendable {
    case required
    case optional
}

/// Shared by the package planner and the app's daily preflight.
struct TravelPackingUsage: Codable, Hashable, Sendable {
    var primaryDays: Set<Int> = []
    var alternativeDays: Set<Int> = []
    var requirement: TravelPackingRequirement { primaryDays.isEmpty ? .optional : .required }
    var plannedDays: [Int] { primaryDays.union(alternativeDays).sorted() }

    mutating func record(day: Int, primary: Bool) {
        if primary { primaryDays.insert(day) } else { alternativeDays.insert(day) }
    }
}
