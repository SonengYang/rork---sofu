import UIKit

/// Image prompts for 4.0: flat lays, 360° views, makeup / hair close-ups and the portrait.
/// Every result is shown with "效果示意 · AI 生成".
nonisolated enum Imagery {
    static let angles: [Int] = [0, 45, 90, 135, 180, 225, 270, 315]

    static func angleName(_ deg: Int) -> String {
        switch deg {
        case 0: "正面"
        case 45: "侧前方 45°"
        case 90: "侧面 90°"
        case 135: "侧后方 135°"
        case 180: "背面"
        case 225: "侧后方 225°"
        case 270: "侧面 270°"
        default: "侧前方 315°"
        }
    }

    private static func angleText(_ deg: Int) -> String {
        switch deg {
        case 0: "from the front"
        case 45: "from the front-left, turned 45 degrees"
        case 90: "in full left profile, turned 90 degrees"
        case 135: "from behind-left, turned 135 degrees, showing mostly the back"
        case 180: "from directly behind, showing the back of the outfit and hair"
        case 225: "from behind-right, turned 225 degrees, showing mostly the back"
        case 270: "in full right profile, turned 270 degrees"
        default: "from the front-right, turned 315 degrees"
        }
    }

    private static func run(_ prompt: String, _ images: [Data]) async throws -> UIImage {
        let data = try await AIClient.generateImage(prompt: prompt, images: images, actionId: UUID().uuidString)
        guard let image = ImageCache.downsampled(data) else { throw RecognizeError.unreadable }
        return image
    }

    /// The garment unfolded and laid flat, like a product photo.
    static func flatLay(_ photo: Data, name: String, isShoe: Bool = false) async throws -> UIImage {
        // 鞋子统一展示单只侧面，避免生成一图多鞋的混乱画面。
        let framing = isShoe
            ? "Create a clean product photo of exactly this piece shown in side profile facing left, centred on a plain warm off-white (#F2EFE9) backdrop with a soft natural shadow. Exactly ONE single shoe in frame; never a pair, never two or three shoes in one image."
            : "Create a clean product photo of exactly this piece, unfolded and laid flat, seen from directly above, centred on a plain warm off-white (#F2EFE9) backdrop with a soft natural shadow."
        return try await run("""
        The reference photo shows one garment or accessory (\(name)), possibly folded, hung or worn casually.
        \(framing)
        Keep its exact colour, fabric texture, pattern, buttons, pockets, length and proportions. Do not invent details, \
        no logos added, no hanger, no person, no text, square 1:1 composition.
        """, [photo])
    }


    /// 轻度美颜：磨皮、提亮、轻修下颌，仍一眼是本人。所有含人像的生成共用。
    static let retouch = """
    Gentle flattering retouch, like a good beauty-camera preset at its lowest level: \
    smooth the skin softly (reduce blemishes, dark circles and uneven texture while keeping natural pores), \
    brighten the complexion about half a shade with a healthy glow, keeping the person's own undertone, \
    and very slightly refine the jawline and cheeks (no more than 3%). \
    Keep the eyes, nose, lips, face shape, body build and proportions as they are; never make them look like someone else.
    """

    /// The same person in the same outfit seen from another angle.
    static func spin(front: Data, pieces: [Data], backs: [Data] = [], names: String = "", deg: Int) async throws -> UIImage {
        let backNote = backs.isEmpty
            ? "Infer the unseen back and sides from each garment's type and cut (\(names)); keep them plain and realistic, never invent prints or logos on the back."
            : "The last \(backs.count) image(s) show the BACK of some garments; use them exactly for the back view."
        return try await run("""
        The first image is a full-body photo of a person wearing an outfit. The other images are the garments. \(backNote)
        Create one photorealistic full-body photo of THE SAME PERSON in THE SAME OUTFIT, same hair, same setting and light, \
        seen \(angleText(deg)). The whole body from head to shoes in frame, vertical 3:4.
        Keep the person's build and proportions exactly. \(retouch) Match every garment's colour, \
        fabric, cut and length. No text, no watermark, one person only.
        """, [front] + pieces.prefix(4) + backs.prefix(2))
    }

    /// A close-up of the day's makeup or hair on the user's own face.
    static func closeup(person: [Data], kind: String, text: String) async throws -> UIImage {
        let focus = kind == "hair"
            ? "a head-and-shoulders photo from a slight three-quarter angle that clearly shows this hairstyle: \(text)"
            : "a close-up portrait of the face, straight on, that clearly shows this makeup or grooming: \(text)"
        return try await run("""
        Create \(focus).
        It must be THE SAME PERSON as in the reference photo(s): same face shape, eyes, nose, lips and hairline. \
        \(retouch) Soft daylight, plain warm backdrop, \
        no text, no watermark, vertical 4:5.
        """, person)
    }

    /// The user's portrait: one face, one full-body, lightly retouched.
    static func portrait(person: [Data], body: Bool) async throws -> UIImage {
        let what = body
            ? "a front-facing full-body photo standing naturally upright in a plain white T-shirt and blue jeans, head to shoes in frame, vertical 3:4"
            : "a front-facing ID-style head-and-shoulders portrait, looking at the camera, vertical 4:5"
        return try await run("""
        Create \(what) of THE SAME PERSON as in the reference photos, wearing simple plain clothes in neutral colours.
        Keep this exact person's face, features, hair, complexion and body proportions. Only gently soften blemishes and improve lighting. Never slim the face or body, reshape features or lengthen legs. Plain warm off-white backdrop, \
        soft daylight, no text, no watermark.
        """, person)
    }

    /// Circle crops of the try-on image for the detail row (on the phone, no credits).
    static func details(_ image: UIImage) -> [(String, UIImage)] {
        guard let cg = image.cgImage else { return [] }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let side = w * 0.32
        let spots: [(String, CGPoint)] = [
            ("领口", CGPoint(x: 0.5, y: 0.22)),
            ("袖口", CGPoint(x: 0.3, y: 0.52)),
            ("面料", CGPoint(x: 0.52, y: 0.4)),
            ("鞋", CGPoint(x: 0.5, y: 0.93)),
        ]
        return spots.compactMap { name, p in
            let x = min(max(0, p.x * w - side / 2), w - side)
            let y = min(max(0, p.y * h - side / 2), h - side)
            guard let c = cg.cropping(to: CGRect(x: x, y: y, width: side, height: side)) else { return nil }
            return (name, UIImage(cgImage: c))
        }
    }
}
