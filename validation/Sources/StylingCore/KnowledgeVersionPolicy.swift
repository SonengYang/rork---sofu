import Foundation

enum KnowledgeVersionPolicyError: Error, Equatable, Sendable {
    case invalidVersion(String)
    case schemaMismatch(expected: Int, actual: Int)
    case downgrade(current: String, proposed: String)
    case sameVersionContentConflict(version: String)
}

enum KnowledgeVersionDecision: Equatable, Sendable {
    case install
    case unchanged
}

/// Applies independently per library; it never mutates a registry or a data source.
enum KnowledgeVersionPolicy {
    static func evaluate(
        current: KnowledgeSourceDescriptor?,
        proposed: KnowledgeSourceDescriptor,
        supportedSchemaVersion: Int
    ) throws -> KnowledgeVersionDecision {
        guard proposed.schemaVersion == supportedSchemaVersion else {
            throw KnowledgeVersionPolicyError.schemaMismatch(
                expected: supportedSchemaVersion, actual: proposed.schemaVersion
            )
        }
        try validateVersion(proposed.dataVersion)
        guard let current else { return .install }
        guard current.library == proposed.library else {
            throw KnowledgeVersionPolicyError.invalidVersion(proposed.dataVersion)
        }
        guard current.schemaVersion == supportedSchemaVersion else {
            throw KnowledgeVersionPolicyError.schemaMismatch(
                expected: supportedSchemaVersion, actual: current.schemaVersion
            )
        }
        try validateVersion(current.dataVersion)
        let comparison = compare(proposed.dataVersion, current.dataVersion)
        if comparison < 0 {
            throw KnowledgeVersionPolicyError.downgrade(
                current: current.dataVersion, proposed: proposed.dataVersion
            )
        }
        if comparison == 0 {
            guard current.contentDigest == proposed.contentDigest else {
                throw KnowledgeVersionPolicyError.sameVersionContentConflict(version: proposed.dataVersion)
            }
            return .unchanged
        }
        return .install
    }

    private static func validateVersion(_ value: String) throws {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isNumber } }),
              parts.allSatisfy({ UInt64($0) != nil }) else {
            throw KnowledgeVersionPolicyError.invalidVersion(value)
        }
    }

    /// Numeric dotted versions; missing trailing components are treated as zero.
    private static func compare(_ lhs: String, _ rhs: String) -> Int {
        let a = lhs.split(separator: ".").compactMap { UInt64($0) }
        let b = rhs.split(separator: ".").compactMap { UInt64($0) }
        for index in 0..<max(a.count, b.count) {
            let av = index < a.count ? a[index] : 0
            let bv = index < b.count ? b[index] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }
}
