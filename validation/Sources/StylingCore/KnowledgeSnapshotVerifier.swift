import Foundation

enum KnowledgeSnapshotVerificationError: Error, Equatable, Sendable {
    case missingDescriptor(KnowledgeLibrary)
    case duplicateDescriptor(KnowledgeLibrary)
    case invalidDescriptor(KnowledgeLibrary)
    case manifestMetadataMissing(KnowledgeLibrary)
    case manifestMismatch(KnowledgeLibrary)
    case recordCountMismatch(KnowledgeLibrary, expected: Int, actual: Int)
    case digestMismatch(KnowledgeLibrary, expected: String, actual: String)
}

/// Validates a complete three-library snapshot without changing or installing it.
enum KnowledgeSnapshotVerifier {
    static func verify(
        snapshot: KnowledgeSnapshot,
        descriptors: [KnowledgeSourceDescriptor]
    ) throws {
        var byLibrary: [KnowledgeLibrary: KnowledgeSourceDescriptor] = [:]
        for descriptor in descriptors {
            guard byLibrary[descriptor.library] == nil else {
                throw KnowledgeSnapshotVerificationError.duplicateDescriptor(descriptor.library)
            }
            guard !descriptor.sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  descriptor.schemaVersion > 0,
                  !descriptor.dataVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  descriptor.recordCount >= 0,
                  isSHA256(descriptor.contentDigest),
                  !descriptor.updatedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw KnowledgeSnapshotVerificationError.invalidDescriptor(descriptor.library)
            }
            byLibrary[descriptor.library] = descriptor
        }

        for library in KnowledgeLibrary.allCases {
            guard let descriptor = byLibrary[library] else {
                throw KnowledgeSnapshotVerificationError.missingDescriptor(library)
            }
            let version = snapshot.manifest.libraries.version(for: library)
            guard let manifestCount = version.recordCount,
                  let manifestDigest = version.contentDigest,
                  let manifestUpdatedAt = version.updatedAt else {
                throw KnowledgeSnapshotVerificationError.manifestMetadataMissing(library)
            }
            guard version.schemaVersion == descriptor.schemaVersion,
                  version.dataVersion == descriptor.dataVersion,
                  manifestCount == descriptor.recordCount,
                  manifestDigest == descriptor.contentDigest,
                  manifestUpdatedAt == descriptor.updatedAt else {
                throw KnowledgeSnapshotVerificationError.manifestMismatch(library)
            }
            let actualCount = records(in: library, snapshot: snapshot).count
            guard actualCount == descriptor.recordCount else {
                throw KnowledgeSnapshotVerificationError.recordCountMismatch(
                    library, expected: descriptor.recordCount, actual: actualCount
                )
            }
            let actualDigest = try contentDigest(for: library, snapshot: snapshot)
            guard actualDigest == descriptor.contentDigest else {
                throw KnowledgeSnapshotVerificationError.digestMismatch(
                    library, expected: descriptor.contentDigest, actual: actualDigest
                )
            }
        }
    }

    static func contentDigest(for library: KnowledgeLibrary, snapshot: KnowledgeSnapshot) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data: Data
        switch library {
        case .technique: data = try encoder.encode(snapshot.techniques.sorted { $0.id < $1.id })
        case .accessory: data = try encoder.encode(snapshot.accessories.sorted {
            if $0.priorityLevel != $1.priorityLevel { return $0.priorityLevel > $1.priorityLevel }
            return $0.id < $1.id
        })
        case .anchor: data = try encoder.encode(snapshot.anchors.sorted { $0.id < $1.id })
        }
        return SHA256Digest.hex(data)
    }

    private static func records(in library: KnowledgeLibrary, snapshot: KnowledgeSnapshot) -> [String] {
        switch library {
        case .technique: snapshot.techniques.map(\.id)
        case .accessory: snapshot.accessories.map(\.id)
        case .anchor: snapshot.anchors.map(\.id)
        }
    }

    private static func isSHA256(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { $0.isHexDigit }
    }
}

/// Small, dependency-free SHA-256 implementation for Linux and iOS portability.
private enum SHA256Digest {
    private static let constants: [UInt32] = [
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
        0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
        0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
        0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
        0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
    ]
    private static func rotate(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    static func hex(_ input: Data) -> String {
        var message = [UInt8](input)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { message.append(UInt8((bitLength >> UInt64(shift)) & 0xff)) }

        var h: [UInt32] = [0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]
        for offset in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = offset + i * 4
                w[i] = (UInt32(message[j]) << 24) | (UInt32(message[j+1]) << 16) | (UInt32(message[j+2]) << 8) | UInt32(message[j+3])
            }
            for i in 16..<64 {
                let s0 = rotate(w[i-15],7) ^ rotate(w[i-15],18) ^ (w[i-15] >> 3)
                let s1 = rotate(w[i-2],17) ^ rotate(w[i-2],19) ^ (w[i-2] >> 10)
                w[i] = w[i-16] &+ s0 &+ w[i-7] &+ s1
            }
            var a=h[0], b=h[1], c=h[2], d=h[3], e=h[4], f=h[5], g=h[6], hh=h[7]
            for i in 0..<64 {
                let s1=rotate(e,6)^rotate(e,11)^rotate(e,25)
                let ch=(e & f) ^ ((~e) & g)
                let t1=hh &+ s1 &+ ch &+ constants[i] &+ w[i]
                let s0=rotate(a,2)^rotate(a,13)^rotate(a,22)
                let maj=(a & b) ^ (a & c) ^ (b & c)
                let t2=s0 &+ maj
                hh=g; g=f; f=e; e=d &+ t1; d=c; c=b; b=a; a=t1 &+ t2
            }
            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
            h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }
}
