import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// On-device background removal: the garment is lifted out and placed on the app's one backdrop colour.
/// Free and private; falls back to the original photo when Vision finds nothing.
nonisolated enum Cutout {
    /// #EFECE6, the shared backdrop for every garment picture.
    static let backdrop = CIColor(red: 0xEF / 255, green: 0xEC / 255, blue: 0xE6 / 255)

    static func make(_ image: UIImage) async -> UIImage {
        await Task.detached(priority: .userInitiated) {
            render(image) ?? normalized(image, maxEdge: 1280)
        }.value
    }

    static func normalized(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let scale = min(1, maxEdge / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func render(_ original: UIImage) -> UIImage? {
        let image = normalized(original, maxEdge: 1280)
        guard let cg = image.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
        } catch {
            #if DEBUG
            print("cutout_failed \(error.localizedDescription)")
            #endif
            return nil
        }
        guard let obs = request.results?.first, !obs.allInstances.isEmpty,
              let masked = try? obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: true)
        else { return nil }

        return compose(masked)
    }

    static func separate(_ image: UIImage) async -> [UIImage] {
        await Task.detached(priority: .userInitiated) {
            guard let cg = image.cgImage else { return [UIImage]() }
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
            let request = VNGenerateForegroundInstanceMaskRequest()
            do { try handler.perform([request]) } catch { return [] }
            guard let obs = request.results?.first, (2...20).contains(obs.allInstances.count) else { return [] }
            return obs.allInstances.compactMap { index -> UIImage? in
                guard let buffer = try? obs.generateMaskedImage(ofInstances: IndexSet(integer: index),
                    from: handler, croppedToInstancesExtent: true) else { return nil }
                return compose(buffer)
            }
        }.value
    }

    private static func compose(_ masked: CVPixelBuffer) -> UIImage? {
        let cut = CIImage(cvPixelBuffer: masked)
        let w = cut.extent.width, h = cut.extent.height
        guard w > 20, h > 20 else { return nil }
        // Square canvas, garment at ~84% of the longer side, centred.
        let side = max(w, h) / 0.84
        let canvas = CGRect(x: 0, y: 0, width: side, height: side)
        let placed = cut.transformed(by: CGAffineTransform(translationX: (side - w) / 2 - cut.extent.minX,
                                                           y: (side - h) / 2 - cut.extent.minY))
        let bg = CIImage(color: backdrop).cropped(to: canvas)
        let composed = placed.composited(over: bg)
        let ctx = CIContext()
        guard let out = ctx.createCGImage(composed, from: canvas) else { return nil }
        #if DEBUG
        print("cutout_done size=\(Int(side))")
        #endif
        return UIImage(cgImage: out)
    }
}
