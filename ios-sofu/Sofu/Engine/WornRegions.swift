import Foundation
#if canImport(Vision)
import Vision
import UIKit
#endif

/// Normalized, bottom-left Vision coordinates. Suggestions only, never garment masks.
nonisolated enum WornRegions {
    static func boxes(shoulders: [CGPoint], hips: [CGPoint], knees: [CGPoint], ankles: [CGPoint],
                      faceBottom: CGFloat?) -> [CGRect] {
        guard shoulders.count == 2, hips.count == 2 else { return [] }
        let width = abs(shoulders[0].x - shoulders[1].x)
        let top = max(shoulders[0].y, shoulders[1].y)
        let waist = (hips[0].y + hips[1].y) / 2
        let length = top - waist
        guard width > 0.08, length > 0.12,
              abs(shoulders[0].y - shoulders[1].y) < length * 0.3,
              abs(hips[0].y - hips[1].y) < length * 0.3 else { return [] }
        func region(_ points: [CGPoint], from upper: CGFloat, to lower: CGFloat, margin: CGFloat) -> CGRect {
            let left = max(0, (points.map(\.x).min() ?? 0) - margin)
            let right = min(1, (points.map(\.x).max() ?? 1) + margin)
            return CGRect(x: left, y: 1 - upper, width: right - left, height: upper - lower)
        }
        let safeTop = min(faceBottom.map { $0 - 0.015 } ?? top, top + length * 0.12)
        guard safeTop >= top - length * 0.1 else { return [] }
        var result = [region(shoulders + hips, from: safeTop, to: waist, margin: width * 0.25)]
        if knees.count == 2, ankles.count == 2,
           knees.allSatisfy({ $0.y < waist - 0.06 }),
           let knee = knees.map(\.y).min(), ankles.allSatisfy({ $0.y < knee - 0.06 }),
           let hem = ankles.map(\.y).min(), hem > 0 {
            result.append(region(hips + knees + ankles, from: waist, to: hem, margin: width * 0.22))
        }
        return result
    }

    #if canImport(Vision)
    static func suggest(_ image: UIImage) async -> [UIImage] {
        await Task.detached(priority: .userInitiated) { () -> [UIImage] in
            guard let cg = image.cgImage else { return [] }
            let request = VNDetectHumanBodyPoseRequest()
            let faces = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
            guard (try? handler.perform([request, faces])) != nil, request.results?.count == 1,
                  (faces.results?.count ?? 0) <= 1,
                  let points = try? request.results?.first?.recognizedPoints(.all) else { return [] }
            typealias Joint = VNHumanBodyPoseObservation.JointName
            func pair(_ a: Joint, _ b: Joint) -> [CGPoint] {
                [a,b].compactMap { key in
                    guard let point = points[key], point.confidence >= 0.6 else { return nil }
                    return point.location
                }
            }
            let areas = boxes(shoulders: pair(.leftShoulder,.rightShoulder), hips: pair(.leftHip,.rightHip),
                              knees: pair(.leftKnee,.rightKnee), ankles: pair(.leftAnkle,.rightAnkle),
                              faceBottom: faces.results?.first?.boundingBox.minY)
            return areas.compactMap { rect -> UIImage? in
                let pixels = rect.applying(CGAffineTransform(scaleX: CGFloat(cg.width), y: CGFloat(cg.height))).integral
                guard pixels.width >= 96, pixels.height >= 96, let crop = cg.cropping(to: pixels) else { return nil }
                return UIImage(cgImage: crop)
            }
        }.value
    }
    #endif
}
