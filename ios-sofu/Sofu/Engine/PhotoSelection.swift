import Foundation
#if canImport(Vision)
import Vision
#endif

/// Only local, temporary observations. No identity inference or body measurements.
nonisolated struct PhotoSelection: Sendable {
    var data: Data
    var face: Double?
    var full: Double?
    var ambiguous = false

    static func choose(_ input: [Self], limit: Int, faceFirst: Bool) -> [Data] {
        let usable = input.filter { !$0.ambiguous }
        var order: [Int] = []
        for face in [faceFirst, !faceFirst] {
            let ranked = usable.indices.filter { (face ? usable[$0].face : usable[$0].full) != nil }
                .sorted { a, b in
                    let x = (face ? usable[a].face : usable[a].full) ?? 0
                    let y = (face ? usable[b].face : usable[b].full) ?? 0
                    return x == y ? a < b : x > y
                }
            if let best = ranked.first, !order.contains(best) { order.append(best) }
        }
        for i in usable.indices where !order.contains(i) && (usable[i].face != nil || usable[i].full != nil) { order.append(i) }
        for i in usable.indices where !order.contains(i) { order.append(i) }
        return order.prefix(limit).map { usable[$0].data }
    }

    static func inspect(_ photos: [Data]) async -> [Self] {
        #if canImport(Vision)
        return await Task.detached(priority: .userInitiated) {
            photos.map { data in
                autoreleasepool { () -> Self in
                    var sample = Self(data: data)
                    let faces = VNDetectFaceCaptureQualityRequest()
                    let poses = VNDetectHumanBodyPoseRequest()
                    let handler = VNImageRequestHandler(data: data, options: [:])
                    guard (try? handler.perform([faces, poses])) != nil else { return sample }
                    let people = poses.results ?? []
                    let heads = faces.results ?? []
                    sample.ambiguous = people.count > 1 || heads.count > 1
                    if let head = heads.first, let quality = head.faceCaptureQuality?.doubleValue {
                        sample.face = quality * Double(head.boundingBox.width)
                    }
                    if let pose = people.first, let points = try? pose.recognizedPoints(.all) {
                        let keys: [VNHumanBodyPoseObservation.JointName] = [.nose,.leftShoulder,.rightShoulder,.leftHip,.rightHip,.leftAnkle,.rightAnkle]
                        let visible = keys.compactMap { points[$0] }
                        if visible.count == keys.count, visible.allSatisfy({ $0.confidence >= 0.5 }),
                           let nose = points[.nose], let ankle = points[.leftAnkle], nose.location.y - ankle.location.y > 0.45 {
                            sample.full = Double(nose.location.y - ankle.location.y) * Double(visible.map(\.confidence).min() ?? 0)
                        }
                    }
                    return sample
                }
            }
        }.value
        #else
        return photos.map { Self(data: $0) }
        #endif
    }
}
