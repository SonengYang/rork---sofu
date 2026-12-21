import Foundation
import UIKit

/// Reads the user's own photos into a short portrait (face shape, hair, build, undertone).
/// Only after portraitConsent. The result stays on the phone and is used only to pick hair and colours.
nonisolated enum PortraitAnalyzer {
    private static var portraitProps: [String: Any] {
        [
            "faceShape": ["type": "string", "enum": ["鹅蛋脸", "圆脸", "方脸", "长脸", "心形脸", "菱形脸"]],
            "hair": ["type": "string"],
            "hairLength": ["type": "string", "enum": ["short", "medium", "long"]],
            "body": ["type": "string"],
            "undertone": ["type": "string", "enum": ["warm", "cool", "neutral"]],
        ]
    }

    private static let guide = """
    - faceShape：最接近的脸型。
    - hair：现在的发型，不超过 12 字，写长度、卷直、颜色、刘海（如“齐肩微卷、深棕、无刘海”）。
    - hairLength：short 短发（不过耳）、medium 中长（耳下到锁骨）、long 长发（过锁骨）。
    - body：身形比例，不超过 16 字，只写中性的比例事实（如“肩宽与胯同宽、腿长占比高”），不用胖瘦美丑等评价词。
    - undertone：肤色冷暖，看手腕、脖子和脸的底色。
    """

    static func analyze(_ photos: [Data]) async throws -> PortraitInfo {
        let prompt = """
        这几张照片是同一个人（读者本人）。综合所有照片，返回 JSON 描述这个人，用来给他/她挑发型和颜色，不做任何评价。
        \(guide)
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["faceShape", "hair", "hairLength", "body", "undertone"], "properties": portraitProps,
        ]
        let json = try await AIClient.json(name: "portrait", schema: schema,
                                           content: [AIClient.text(prompt)] + photos.map(AIClient.image),
                                           actionId: UUID().uuidString, maxTokens: 400)
        return try JSONDecoder().decode(PortraitInfo.self, from: json)
    }

    nonisolated struct Check: Codable, Sendable {
        var samePerson: Bool
        var changed: Bool
        var faceShape: String
        var hair: String
        var hairLength: String
        var body: String
        var undertone: String

        var info: PortraitInfo {
            PortraitInfo(faceShape: faceShape, hair: hair, hairLength: hairLength, body: body, undertone: undertone)
        }
    }

    /// Compares a new outfit photo with the saved portrait.
    static func check(_ photo: Data, against current: PortraitInfo) async throws -> Check {
        let prompt = """
        读者之前的画像：脸型\(current.faceShape)；发型\(current.hair)；身形\(current.body)；冷暖 \(current.undertone)。
        这是读者新拍的一张穿搭照。返回 JSON：
        - samePerson：照片里是一个清楚可见的人、看起来是读者本人时为 true；没人、多人或看不清为 false。
        - changed：只有发型明显变了（长度、颜色、烫染、剪了刘海）或身形比例明显变了才为 true；光线、角度、妆容、衣服不同不算。
        其余字段按这张照片重新描述：
        \(guide)
        """
        var props = portraitProps
        props["samePerson"] = ["type": "boolean"]
        props["changed"] = ["type": "boolean"]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["samePerson", "changed", "faceShape", "hair", "hairLength", "body", "undertone"], "properties": props,
        ]
        let json = try await AIClient.json(name: "portrait_check", schema: schema,
                                           content: [AIClient.text(prompt), AIClient.image(photo)],
                                           actionId: UUID().uuidString, maxTokens: 400,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        return try JSONDecoder().decode(Check.self, from: json)
    }
}

/// The user's own face and body wearing an outfit, with the day's hair and makeup.
nonisolated enum TryOnGenerator {
    struct Piece: Sendable {
        var line: String
        var image: Data?
    }

    /// 8.3: everything known about a garment, so the picture keeps its details (not just its colour).
    static func describe(_ item: Item, in ordered: [Item]) -> String {
        // Editing the swatch preserves the wardrobe title. Only detach an unambiguous
        // old “X色” prefix from an exact shoe subtype, never free text or secondary colours.
        let colour = item.colorName.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = item.name
        if item.slot == .shoes, item.color2 == nil, ColorScience.isValidHex(item.color),
           title.prefix(2).last == "色", !title.hasPrefix(colour),
           title.hasSuffix("靴") || title.hasSuffix("鞋"),
           AnchorParser.colours.contains(where: { $0.0 == colour || $0.0 + "色" == colour }),
           AnchorParser.colours.contains(where: { $0.0 + "色" == String(title.prefix(2)) }) {
            let subtype = String(title.dropFirst(2))
            if AnchorParser.subtypeWords[subtype] != nil { title = subtype }
        }
        var line = "\(item.slot.label): \(colour) \(title)"
        var details: [String] = []
        if let s = item.styleName, !s.isEmpty { details.append(s) }
        if let k = item.kind, !k.isEmpty, !item.name.contains(k) { details.append(k) }
        if let f = item.fabric, !f.isEmpty { details.append("fabric \(f)") }
        if let c = item.collar, !c.isEmpty { details.append("collar \(c)") }
        if let s = item.sleeve, !s.isEmpty { details.append("sleeve \(s)") }
        // Match the reviewed outerwear length used by the planner, even after a tag becomes stale.
        if item.slot == .outer {
            switch item.coatLength {
            case "short": details.append("short length, no lower than the hip")
            case "hip": details.append("hip length")
            case "knee": details.append("knee length")
            case "long": details.append("below-knee length")
            default:
                let long = item.tags.contains("long")
                if long != item.tags.contains("short") {
                    details.append(long ? "long length" : "short / cropped length")
                }
            }
        } else {
            if item.tags.contains("long") { details.append("long length") }
            if item.tags.contains("short") { details.append("short / cropped length") }
        }
        // Describe the recorded cut, independently of the wearer's sizing feedback.
        switch styleFitTag(item.fit, extreme: item.fitExtreme) {
        case "紧身": details.append("tight fit")
        case "Oversize": details.append("oversized fit")
        case "修身": details.append("slim fit")
        case "微宽松": details.append("loose fit")
        case "合身": details.append("regular fit")
        default: break
        }
        if !details.isEmpty { line += " (" + details.joined(separator: ", ") + ")" }
        if let role = Layering.tryOnRole(item, in: ordered) { line += ", \(role)" }
        if ColorScience.isValidHex(item.color) { line += ", colour exactly \(item.color)" }
        if let c2 = item.color2, ColorScience.isValidHex(c2) { line += ", secondary colour exactly \(c2)" }
        return line
    }

    static func generate(person: [Data], pieces: [Piece], style: DailyStyle?, gender: String,
                         setting: String, actionId: String, styleChoice: String? = nil,
                         facialHair: String? = nil, wearing: String? = nil,
                         details: String? = nil, body: String? = nil, avoid: String? = nil) async throws -> UIImage {
        let withImages = pieces.filter { $0.image != nil }
        var lines: [String] = []
        for (i, p) in withImages.enumerated() {
            lines.append("- Garment image \(i + 1): \(p.line)")
        }
        for p in pieces where p.image == nil {
            lines.append("- (no image) \(p.line)")
        }
        // Identity lock: hair and facial hair stay exactly as in the reference photos
        // unless the user accepted a specific look.
        var identity = """
        Hair: keep the hair EXACTLY as in the reference photos — same length, style, part, curl and colour. 
        Do not restyle, cut, lengthen or shorten it.
        """
        // Facial hair, decided by what the portrait read, never left to the model's guess.
        var beardLine: String
        let fh = facialHair?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if fh.isEmpty {
            beardLine = """
            Facial hair: match the reference photos exactly. If they show no beard or moustache, the result shows none either — \
            no added stubble, no beard shadow. Never add facial hair the reference photos do not have.
            """
        } else if fh.contains("无") {
            beardLine = "This person is CLEAN-SHAVEN with smooth bare skin on the face: absolutely no beard, no moustache, no stubble, no beard shadow. Do not add any facial hair."
        } else {
            beardLine = "Facial hair: this person has \(fh). Reproduce exactly that — no more, no less."
        }
        identity += "\n" + beardLine
        if let choice = styleChoice, !choice.isEmpty {
            identity = """
            Hair / grooming: the person chose this look for themselves: \(choice). Show it exactly, while keeping the same face.
            \(beardLine)
            """
        }
        // On a clean-shaven face even a grooming line about beards can make the model draw one: drop it.
        var makeupText = style?.makeup ?? ""
        if fh.contains("无") {
            let clauses = makeupText.split(whereSeparator: { "，、；。".contains($0) })
            let kept = clauses.filter { !$0.contains("胡") }
            if kept.count != clauses.count { makeupText = kept.joined(separator: "，") }
        }
        var styleText = ""
        if let s = style {
            styleText = """
            Makeup / grooming for the day (does not change hair or facial hair): \(makeupText).
            Accessories: \(s.accessory).
            """
        }
        let prompt = composePrompt(person: person.count, identity: identity, gender: gender, body: body, styleText: styleText,
                                   lines: lines, wearing: wearing, details: details, setting: setting, avoid: avoid)
        let images = person + withImages.compactMap(\.image)
        let data = try await AIClient.generateImage(prompt: prompt, images: images, actionId: actionId)
        guard let image = ImageCache.downsampled(data) else { throw RecognizeError.unreadable }
        #if DEBUG
        print("tryon_done bytes=\(data.count)")
        #endif
        return image
    }

    /// 拼出完整提示词；avoid 有值时放在最末尾。
    static func composePrompt(person: Int, identity: String, gender: String, body: String?, styleText: String,
                              lines: [String], wearing: String?, details: String?, setting: String, avoid: String?) -> String {
        var prompt = """
        Create one photorealistic full-body photograph of THE SAME PERSON shown in the first \(person) reference photo(s), \
        wearing the outfit made of the garments in the following image(s).

        Identity is the top priority: keep this exact person's face, facial features, face shape, eye shape, nose, lips, \
        skin undertone, hairline, height and body proportions and build. They must look instantly like themselves.
        \(identity)
        \(Imagery.retouch) Upright natural posture. \
        Do NOT slim the body, enlarge the eyes, change the nose, or make them look like a model.
        Person: \(gender).
        \(body ?? "")
        \(styleText)
        Outfit (match each garment's colour, fabric, cut and length exactly; the garment photos are on a plain backdrop):
        \(lines.joined(separator: "\n"))
        Detail fidelity is mandatory: each garment must be recognisably THE SAME piece as its photo, not a generic version. \
        Copy its pattern and print exactly (stripes keep their width and spacing, checks their scale, prints their motif), \
        its knit or weave texture, collar shape, placket, buttons (count, colour, position), zips, pockets, seams, cuffs, \
        hem shape, logos or embroidery already on it, and its length on the body. Shoes keep their exact shape, toe, sole \
        colour and thickness, laces or buckles. Do not add, remove or simplify any detail.
        Garments are listed from the skin outwards: every listed garment must be worn and visible at once, layered in that order \
        (inner layers peeking out at the collar, cuffs or hem; a skirt listed with trousers is worn over them).
        \(wearing.map { "How it is worn (inner to outer, follow exactly): \($0)" } ?? "")
        \(details ?? "")
        Colour accuracy is mandatory: every garment must keep EXACTLY the colour of its photo and the hex given above — \
        same hue, same lightness, same saturation. Neutral white balance; no colour grading, no warm tint, no filter, \
        no golden-hour cast; whites stay white and greys stay neutral.
        Even, soft lighting across the whole outfit. Do not reproduce glare, hot-spot highlights or bright patches \
        visible in the garment photos; fabric shading must follow the body smoothly, with no lighter or darker patch on the cloth.

        Setting: \(setting). Neutral, even daylight (about 5500K, no warm or cool cast), eye-level camera, standing relaxed, the whole body from head to shoes in frame, \
        vertical 3:4 composition. No text, no logos added, no watermark, one person only.
        """
        if let a = avoid?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
            prompt += "\nAvoid: \(a)"
        }
        return prompt
    }
}

extension UIImage {
    /// Resized JPEG for AI requests.
    nonisolated func jpeg(maxEdge: CGFloat, quality: CGFloat = 0.78) -> Data? {
        let scale = min(1, maxEdge / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
