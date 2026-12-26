import Foundation

/// Structured evaluation of the existing StyleBook. Evidence is soft; unknown facts never
/// create penalties, hard constraints, or invented personal attributes.
enum StylingStyleBookEvaluator {
    static func evaluate(garments: [StylingGarment], body: BodyProportionProfile?, request: StylingRequest) -> [StylingStyleBookEvidence] {
        // Project only confirmed garment-level facts into StyleBook evaluation.
        // Request/body/weather/occasion inputs remain untouched and retain their existing paths.
        let observedGarments = garments.map(confirmedGarmentFacts)
        var result: [StylingStyleBookEvidence] = []
        result.append(contentsOf: color(observedGarments))
        result.append(contentsOf: colorMetrics(observedGarments))
        result.append(contentsOf: proportion(observedGarments, body))
        result.append(contentsOf: silhouetteLength(observedGarments, body))
        result.append(contentsOf: material(observedGarments, request.lifestyle.weather))
        result.append(contentsOf: layering(observedGarments))
        result.append(contentsOf: occasion(observedGarments, request))
        result.append(contentsOf: accessories(observedGarments))
        result.append(contentsOf: footwearAndBag(observedGarments))
        result.append(contentsOf: genderInclusive(observedGarments, body))
        result.append(contentsOf: appearance(request.appearance, observedGarments, request))
        return result
    }

    /// Copies the garment and removes only facts whose field-level confirmation gate fails.
    /// Missing legacy provenance is treated as confirmed by the shared compatibility contract.
    private static func confirmedGarmentFacts(_ source: StylingGarment) -> StylingGarment {
        var garment = source
        if !StylingAttributeConfirmation.isConfirmed("color", aliases: ["colorName"], for: source) {
            garment.colorHex = nil
            garment.secondaryColorHex = nil
            garment.colorFamily = nil
            garment.colorTone = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("fit", for: source) {
            garment.fit = nil
            garment.fitExtreme = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("silhouette", for: source) {
            garment.silhouette = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("length", for: source) {
            garment.length = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("coatLength", for: source) {
            garment.coatLength = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("waistRise", for: source) {
            garment.waistRise = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("thickness", for: source) {
            garment.thickness = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("fabric", for: source) {
            garment.fabric = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("materialFeel", for: source) {
            garment.materialFeel = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("structure", for: source) {
            garment.structure = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("sheen", for: source) {
            garment.sheen = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("knit", for: source) {
            garment.knit = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("style", for: source) {
            garment.styleCues = []
        }
        if !StylingAttributeConfirmation.isConfirmed("styleName", for: source) {
            garment.styleName = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("metal", for: source) { garment.metal = nil }
        if !StylingAttributeConfirmation.isConfirmed("tags", for: source) { garment.legacyTags = [] }
        if !StylingAttributeConfirmation.isConfirmed("jewelrySubtype", for: source) { garment.jewelrySubtype = nil }
        if !StylingAttributeConfirmation.isConfirmed("hatStyle", for: source) { garment.hatStyle = nil }
        if !StylingAttributeConfirmation.isConfirmed("collar", for: source) { garment.collar = nil }
        if !StylingAttributeConfirmation.isConfirmed("neckline", for: source) { garment.neckline = nil }
        if !StylingAttributeConfirmation.isConfirmed("line", for: source) { garment.garmentLine = nil }
        return garment
    }

    private static func evidence(_ id: String, _ domain: String, _ dimension: StylingScoreDimension?,
        _ score: Double?, _ confidence: Double, _ garments: [StylingGarment],
        _ facts: [String], _ guidance: String) -> StylingStyleBookEvidence {
        StylingStyleBookEvidence(id: id, domain: domain, dimension: dimension, score: score,
            confidence: confidence, garmentIDs: garments.map(\.id), observedFacts: facts, guidance: guidance)
    }
    private static func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private static func has(_ s: String, _ terms: [String]) -> Bool { terms.contains { norm(s).contains(norm($0)) } }

    private static func color(_ g: [StylingGarment]) -> [StylingStyleBookEvidence] {
        var out: [StylingStyleBookEvidence] = []
        let known = g.compactMap { x -> (StylingGarment, String)? in
            guard let c = x.colorFamily else { return nil }
            let trimmedColor = c.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedColor.isEmpty else { return nil }
            return (x, trimmedColor)
        }
        let families = Set(known.map { norm($0.1) })
        if families.count >= 2 {
            out.append(evidence("color.maximum-three-families","color",.visualHarmony,
                families.count <= 3 ? 92 : 58,0.72,known.map{$0.0},known.map{"\($0.0.id):\($0.1)"},
                families.count <= 3 ? "已知主色系不超过三类，符合 StyleBook 配色收敛原则。" : "已知主色系超过三类，可收敛色系；不作硬性禁用。"))
        }
        let accents = g.filter(\.isAccent)
        if !accents.isEmpty {
            let upper = accents.contains { [.top,.outerwear,.onePiece].contains($0.role) }
            out.append(evidence("color-single-accent-near-face","color",.visualHarmony,
                accents.count == 1 ? 94 : 52,0.75,accents,accents.map{"\($0.id):accent"},
                accents.count == 1 && upper ? "唯一亮色重点位于上半身，接近面部。" :
                accents.count == 1 ? "仅有一个亮色重点，但不在上半身；不推断提气色效果。" : "存在多个亮色重点，建议保留一个主焦点。"))
        }
        if let shoe = g.first(where:{$0.role == .shoes}), let bag = g.first(where:{$0.role == .bag}),
           let a = shoe.colorTone, let b = bag.colorTone {
            let match = a == b || a == "neutral" || b == "neutral"
            out.append(evidence("color-shoe-bag-tone","color",.visualHarmony,match ? 90 : 62,0.68,[shoe,bag],
                ["\(shoe.id):\(a)","\(bag.id):\(b)"],match ? "鞋与包冷暖/中性色调相互承接。" : "鞋与包色调不同，可用同深浅或中性色建立呼应。"))
        }
        if let shoe = g.first(where:{$0.role == .shoes}), let bottom = g.first(where:{$0.role == .bottom}),
           let a = shoe.colorFamily, let b = bottom.colorFamily {
            out.append(evidence("color-shoe-bottom-echo","color",.visualHarmony,norm(a)==norm(b) ? 92 : 76,0.62,[shoe,bottom],
                ["\(shoe.id):\(a)","\(bottom.id):\(b)"],norm(a)==norm(b) ? "鞋与下装同色，形成连续色彩关系。" : "鞋与下装有区分；不因未同色而负面扣分。"))
        }
        let tones = g.compactMap(\.colorTone).filter{["warm","cool"].contains($0)}
        if tones.contains("warm") && tones.contains("cool") {
            let bridge = g.contains{["neutral","white","black","grey","gray","白","黑","灰","米"].contains(norm($0.colorTone ?? $0.colorFamily ?? ""))}
            out.append(evidence("color-temperature-bridge","color",.visualHarmony,bridge ? 90 : 64,0.65,g,
                g.compactMap{ garment in garment.colorTone.map{"\(garment.id):\($0)"} },bridge ? "冷暖色并置时有中性色过渡。" : "同时出现冷暖色，未观察到中性色过渡；可检查连接关系。"))
        }
        let metals = g.filter{$0.role == .accessory}.compactMap{x -> (StylingGarment,String)? in
            guard let m=x.metal, !m.isEmpty else{return nil}; return (x,norm(m))
        }
        if metals.count >= 2 {
            let same=Set(metals.map{$0.1}).count == 1
            out.append(evidence("color-unified-metal","accessory",.simplicity,same ? 94 : 58,0.78,metals.map{$0.0},
                metals.map{"\($0.0.id):\($0.1)"},same ? "已记录的配饰金属色统一。" : "配饰金属色不统一，可统一包扣、腰带扣与首饰的金属方向。"))
        }
        return out
    }


    /// Uses actual hexadecimal colors when present. No color area is fabricated: focal-area
    /// interpretation is emitted only from an explicit accent marker.
    private static func colorMetrics(_ garments: [StylingGarment]) -> [StylingStyleBookEvidence] {
        let measured = garments.compactMap { garment -> (StylingGarment, Double, Double)? in
            guard let hex = garment.colorHex, let metrics = rgbMetrics(hex) else { return nil }
            return (garment, metrics.lightness, metrics.saturation)
        }
        guard measured.count >= 2 else { return [] }
        let lightness = measured.map { $0.1 }
        let saturation = measured.map { $0.2 }
        let lightRange = (lightness.max() ?? 0) - (lightness.min() ?? 0)
        let saturationRange = (saturation.max() ?? 0) - (saturation.min() ?? 0)
        var out: [StylingStyleBookEvidence] = []
        out.append(evidence("color-value-contrast", "colorValue", .visualHarmony,
            lightRange >= 0.12 && lightRange <= 0.55 ? 90 : (lightRange > 0.75 ? 58 : 78),
            0.72, measured.map { $0.0 },
            measured.map { "\($0.0.id):lightness=\(String(format: "%.2f", $0.1))" },
            "依据单品 HEX 实测明度跨度 \(String(format: "%.2f", lightRange)) 评价明暗层次；跨度不是越大越好，需结合整体风格。"))
        if saturationRange >= 0.18 {
            out.append(evidence("color-chroma-hierarchy", "colorChroma", .visualHarmony,
                saturationRange <= 0.55 ? 88 : 66, 0.68, measured.map { $0.0 },
                measured.map { "\($0.0.id):saturation=\(String(format: "%.2f", $0.2))" },
                "依据 HEX 实测纯度差异识别主次；纯度对比适度可形成焦点，强对比并非错误，只提示检查整体意图。"))
        }
        let accents = measured.filter { $0.0.isAccent }
        if !accents.isEmpty {
            out.append(evidence("color-explicit-focal-area", "colorArea", .visualHarmony, nil, 0.82,
                accents.map { $0.0 }, accents.map { "\($0.0.id):isAccent=true" },
                "仅将用户/识别流程明确标记的亮点作为视觉焦点；没有面积数据，不推算色块占比。"))
        }
        return out
    }

    private static func rgbMetrics(_ raw: String) -> (lightness: Double, saturation: Double)? {
        var hex = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        let r = Double((value >> 16) & 255) / 255
        let g = Double((value >> 8) & 255) / 255
        let b = Double(value & 255) / 255
        let maximum = max(r, g, b), minimum = min(r, g, b)
        let delta = maximum - minimum
        let lightness = (maximum + minimum) / 2
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * lightness - 1))
        return (lightness, saturation)
    }

    private static func silhouetteLength(_ garments: [StylingGarment], _ body: BodyProportionProfile?) -> [StylingStyleBookEvidence] {
        let top = garments.first { $0.role == .top }
        let bottom = garments.first { $0.role == .bottom }
        var out: [StylingStyleBookEvidence] = []
        if let top, let bottom, let topLength = top.length, let bottomRise = bottom.waistRise {
            let shortTop = ["short", "cropped", "短"].contains(norm(topLength))
            let highRise = ["high", "高腰"].contains(norm(bottomRise))
            let longTop = ["long", "hip", "长"].contains(norm(topLength))
            let lowRise = ["low", "低腰"].contains(norm(bottomRise))
            let supportsWaistDefinition = (shortTop && highRise) || (longTop && lowRise)
            out.append(evidence("silhouette-length-waistline", "silhouetteLength", .proportion,
                supportsWaistDefinition ? 90 : 76, 0.7, [top, bottom],
                ["\(top.id):length=\(topLength)", "\(bottom.id):waistRise=\(bottomRise)"],
                supportsWaistDefinition ? "上衣长度与腰位共同形成可观察的腰线关系；是否采用取决于个人审美。" :
                "已记录上衣长度与下装腰位，但没有形成明显腰线强调；这不是错误，可按期望比例决定。"))
        }
        if let outer = garments.first(where: { $0.role == .outerwear }),
           let top, let outerLength = outer.coatLength, let topLength = top.length {
            let sameHem = norm(outerLength) == norm(topLength)
            out.append(evidence("silhouette-layer-hem-relationship", "silhouetteLength", .proportion,
                sameHem ? 78 : 88, 0.62, [outer, top],
                ["\(outer.id):coatLength=\(outerLength)", "\(top.id):length=\(topLength)"],
                sameHem ? "外套与内搭长度接近，层次边界较弱；可作为简洁方案，不自动扣分。" :
                "外套与内搭长度存在差异，形成可见层次边界；需结合实际穿着比例判断。"))
        }
        if let body, body.confidence.isFinite, (0...1).contains(body.confidence), body.confidence >= 0.45, let ratio = body.torsoToLegs,
           ratio.isFinite, (0.55...1.8).contains(ratio),
           let top, let bottom, let fit = top.fit, let rise = bottom.waistRise {
            let emphasis = (ratio > 0.72 && ["short", "cropped", "短"].contains(norm(top.length ?? "")) && ["high", "高腰"].contains(norm(rise)))
            let counterBalance = (ratio < 0.62 && ["regular", "loose", "宽松"].contains(norm(fit)) && ["mid", "normal", "中腰"].contains(norm(rise)))
            out.append(evidence("proportion-body-fit-joint", "proportionFit", .proportion,
                emphasis || counterBalance ? 90 : 78, min(0.9, body.confidence), [top, bottom],
                ["torsoToLegs=\(String(format: "%.3f", ratio))", "\(top.id):fit=\(fit)", "\(bottom.id):waistRise=\(rise)"],
                "将已测量躯干腿部比例与上衣版型、长度及下装腰位联合观察；不将某种显比例技巧设为唯一正确答案。"))
        }
        return out
    }

    private static func layering(_ garments: [StylingGarment]) -> [StylingStyleBookEvidence] {
        let upper = garments.filter { [.top, .outerwear].contains($0.role) }
        guard upper.count >= 2 else { return [] }
        let known = upper.compactMap { garment -> (StylingGarment, Int)? in
            guard let raw = garment.thickness else { return nil }
            let key = norm(raw)
            if ["light", "thin", "轻薄", "薄"].contains(key) { return (garment, 1) }
            if ["medium", "中等", "适中"].contains(key) { return (garment, 2) }
            if ["heavy", "thick", "厚", "厚重"].contains(key) { return (garment, 3) }
            return nil
        }
        guard known.count >= 2 else { return [] }
        let ordered = known.sorted { lhs, rhs in
            let l = lhs.0.role == .top ? 0 : 1
            let r = rhs.0.role == .top ? 0 : 1
            return l == r ? lhs.1 < rhs.1 : l < r
        }
        let monotonic = zip(ordered, ordered.dropFirst()).allSatisfy { pair in pair.0.1 <= pair.1.1 }
        let evidenceOrdered = known.sorted { lhs, rhs in
            let leftRole = lhs.0.role == .top ? 0 : 1
            let rightRole = rhs.0.role == .top ? 0 : 1
            if leftRole != rightRole { return leftRole < rightRole }
            if lhs.0.id != rhs.0.id { return lhs.0.id < rhs.0.id }
            return lhs.1 < rhs.1
        }
        return [evidence("layering-thickness-progression", "layering", .materialHarmony,
            monotonic ? 90 : 72, 0.68, evidenceOrdered.map { $0.0 },
            evidenceOrdered.map { "\($0.0.id):thickness=\($0.1)" },
            monotonic ? "已知内层至外层厚度逐步增加，层次关系清楚；轻薄内搭/中间层/外套只是可用结构之一。" :
            "已知层次厚度并非递增；可形成有意反差，也可检查活动量与穿着舒适度，不作硬性否定。")]
    }

    private static func footwearAndBag(_ garments: [StylingGarment]) -> [StylingStyleBookEvidence] {
        guard let shoe = garments.first(where: { $0.role == .shoes }),
              let bag = garments.first(where: { $0.role == .bag }) else { return [] }
        let shoeCues = Set((shoe.styleCues + (shoe.legacyTags ?? []) + [shoe.styleName ?? ""].filter { !$0.isEmpty }).map(norm))
        let bagCues = Set((bag.styleCues + (bag.legacyTags ?? []) + [bag.styleName ?? ""].filter { !$0.isEmpty }).map(norm))
        let overlap = shoeCues.intersection(bagCues)
        guard !shoeCues.isEmpty || !bagCues.isEmpty else { return [] }
        return [evidence("shoe-bag-style-echo", "accessoryStyle", .visualHarmony,
            overlap.isEmpty ? 76 : 90, 0.58, [shoe, bag],
            ["shoe:\(shoeCues.sorted().joined(separator: ","))", "bag:\(bagCues.sorted().joined(separator: ","))"],
            overlap.isEmpty ? "鞋与包没有共同的已记录风格线索；可通过材质、色调或正式度呼应，不要求完全同风格。" :
            "鞋与包共享已记录风格线索：\(overlap.sorted().joined(separator: "、"))，形成风格呼应。")]
    }

    private static func proportion(_ g: [StylingGarment], _ body: BodyProportionProfile?) -> [StylingStyleBookEvidence] {
        var out:[StylingStyleBookEvidence]=[]
        let top=g.first{$0.role == .top}, bottom=g.first{$0.role == .bottom}
        if let t=top, let b=bottom, let tf=t.fit, let bf=b.fit {
            let loose=["loose","oversized","宽松"].contains(norm(tf)), lower=["loose","oversized","宽松"].contains(norm(bf))
            out.append(evidence("silhouette-volume-balance","proportion",.proportion,loose != lower ? 91 : 72,0.7,[t,b],
                ["\(t.id):fit=\(tf)","\(b.id):fit=\(bf)"],loose != lower ? "上下装松紧形成对比，符合上松下紧或上紧下松的廓形平衡。" : "上下装松紧相近；仍需结合长度、结构和个人比例，不自动判定不协调。"))
        }
        if let t=top,let b=bottom,t.length=="short",b.waistRise=="high" {
            out.append(evidence("silhouette-short-top-high-rise","proportion",.proportion,94,0.82,[t,b],
                ["\(t.id):length=short","\(b.id):waistRise=high"],"短上衣与高腰下装形成明确腰线关系。"))
        }
        if let outer=g.first(where:{$0.role == .outerwear}),let length=outer.coatLength,
           ["short","hip","knee","long"].contains(norm(length)) {
            out.append(evidence("silhouette-outerwear-hem","proportion",.proportion,nil,0.58,[outer],
                ["\(outer.id):coatLength=\(length)"],norm(length)=="hip" ? "外套下摆落在胯部附近；是否影响比例取决于个人胯部位置与版型，需实穿判断。" : "已知外套长度可用于判断腰线与臀部覆盖关系。"))
        }
        if let body,body.confidence.isFinite,(0...1).contains(body.confidence),body.confidence >= 0.45,let ratio=body.torsoToLegs,
           ratio.isFinite,(0.55...1.8).contains(ratio),let t=top,let b=bottom {
            let score = ratio >= 0.72 && t.length=="short" && b.waistRise=="high" ? 92.0 : 78.0
            out.append(evidence("proportion-measured-body-context","proportion",.proportion,score,min(0.9,body.confidence),[t,b],
                ["torsoToLegs=\(String(format:"%.3f",ratio))"],"使用已测量躯干/腿部比例作轻度参考，不将身形分类变成固定模板。"))
        }
        return out
    }

    private static func material(_ g:[StylingGarment],_ weather:StylingWeather)->[StylingStyleBookEvidence] {
        var out:[StylingStyleBookEvidence]=[]
        let groups=g.compactMap{x -> (StylingGarment,String)? in
            let raw=norm([x.materialFeel,x.fabric,x.structure,x.sheen,x.knit,x.thickness].compactMap{$0}.joined(separator:" "))
            let group:String? = has(raw,["crisp","structured","挺括","硬挺"]) ? "structured" :
                has(raw,["soft","drape","drapey","垂坠","柔软"]) ? "soft" :
                has(raw,["textured","肌理","纹理","粗针织","灯芯绒","粗花呢","麂皮"]) ? "textured" :
                has(raw,["smooth","光面","光滑","细腻"]) ? "smooth" : nil
            return group.map{(x,$0)}
        }
        let set=Set(groups.map{$0.1})
        if set.contains("structured") && set.contains("soft") {
            out.append(evidence("material-structured-soft-pair","material",.materialHarmony,94,0.78,groups.map{$0.0},
                groups.map{"\($0.0.id):\($0.1)"},"挺括与柔软材质形成互补，避免整套质感单一。"))
        }
        if set.contains("textured") && set.contains("smooth") {
            out.append(evidence("material-texture-with-smooth","material",.materialHarmony,92,0.72,groups.map{$0.0},
                groups.map{"\($0.0.id):\($0.1)"},"有肌理单品与光面单品形成主次层次。"))
        }
        let glossy=g.filter{["glossy","gloss","亮面"].contains(norm($0.sheen ?? ""))}
        if !glossy.isEmpty {
            out.append(evidence("material-single-gloss-focus","material",.materialHarmony,glossy.count==1 ? 92 : 54,0.7,glossy,
                glossy.map{"\($0.id):\($0.sheen ?? "")"},glossy.count==1 ? "亮面材质集中在一件单品上。" : "多件亮面材质同时出现，可保留一件作为焦点。"))
        }
        if weather.isRaining == true {
            let vulnerable=g.filter{let raw=norm([$0.fabric,$0.materialFeel,$0.name].compactMap{$0}.joined(separator:" "))
                return has(raw,["suede","麂皮","翻毛"]) || ($0.role == .shoes && has(raw,["canvas","帆布"]))}
            if !vulnerable.isEmpty {
                out.append(evidence("material-rain-sensitive","material",.practicality,52,0.86,vulnerable,
                    vulnerable.map{"\($0.id):\($0.fabric ?? $0.name)"},"已知降雨且衣物记录为麂皮/翻毛或帆布鞋，建议换用更耐雨材质。"))
            }
        }
        return out
    }

    /// Structured scene evidence wins over display-only legacy labels.
    private static func isUsableSceneEvidence(_ evidence: StylingSceneFieldEvidence?) -> Bool {
        guard let evidence else { return false }
        return evidence.source == .userSelected ||
            (evidence.confidence >= 0.5 && evidence.isValid())
    }

    private static func structuredOccasion(_ request: StylingRequest) -> StylingOccasionContext? {
        guard let occasion = request.sceneEnvironment?.occasion,
              occasion.resolvedCategory != .unknown,
              isUsableSceneEvidence(occasion.evidence) else { return nil }
        return occasion
    }

    private static func structuredVenue(_ request: StylingRequest) -> StylingVenueContext? {
        guard let venue = request.sceneEnvironment?.venue,
              venue.category != nil, venue.category != .unknown,
              isUsableSceneEvidence(venue.evidence) else { return nil }
        return venue
    }

    private static func accessories(_ g:[StylingGarment])->[StylingStyleBookEvidence] {
        let acc=g.filter{$0.role == .accessory}
        guard !acc.isEmpty else{return []}
        let clothingAccent=g.filter{$0.role != .accessory && $0.isAccent}.count
        let focal=acc.filter{x in has(norm(x.jewelrySubtype ?? ""),["chain_thick","ear_long","ring_bold","bangle","brooch"]) || x.hatStyle=="wide" || x.isAccent}
        let busy=clothingAccent>0 || g.contains{($0.legacyTags ?? []).contains{["print","floral","pattern"].contains(norm($0))}}
        let score=busy && !focal.isEmpty ? 56.0 : (focal.count<=1 ? 91.0:72.0)
        return [evidence("accessory-one-focal-point","accessory",.simplicity,score,0.7,acc,
            acc.map{"\($0.id):\($0.jewelrySubtype ?? $0.hatStyle ?? "accessory")"}+["clothingAccents=\(clothingAccent)","focal=\(focal.count)"],
            busy && !focal.isEmpty ? "衣物已有明显重点，配饰应减量，保留一处焦点。" :
            focal.count<=1 ? "配饰重点不超过一处，整体留白清晰。" : "多个配饰重点并存，可采用大耳环不叠项链、显眼围巾不再加帽子的原则。")]
    }

    private static func genderInclusive(_ g:[StylingGarment],_ body:BodyProportionProfile?)->[StylingStyleBookEvidence] {
        let labeled=g.filter{$0.garmentLine != nil}
        guard !labeled.isEmpty else{return []}
        let fitted=g.filter{$0.fit != nil || $0.fitObservation != .unknown}
        return [evidence("gender-inclusive-fit-over-label","genderInclusive",nil,nil,
            fitted.isEmpty ? 0.35:min(0.78,0.45+(body.flatMap { $0.confidence.isFinite && (0...1).contains($0.confidence) ? $0.confidence : nil } ?? 0)*0.3),labeled,
            labeled.map{"\($0.id):line=\($0.garmentLine ?? "")"}+fitted.map{"\($0.id):fit=\($0.fit ?? $0.fitObservation.rawValue)"},
            fitted.isEmpty ? "男女装标签不作为排除条件；肩线、袖长与实际合身信息不足，本项中性。" :
                "男女装标签不作为排除条件；优先参考已记录合身反馈/版型，而非性别标签。")]
    }

    private static func occasion(_ g:[StylingGarment],_ request:StylingRequest)->[StylingStyleBookEvidence] {
        if request.sceneEnvironment?.occasion.resolvedCategory == .unknown { return [] }
        let structured = structuredOccasion(request)
        let key: String
        if let structured {
            switch structured.resolvedCategory {
            case .businessMeeting, .businessFormal, .interview: key = "business"
            case .date: key = "date"
            case .wedding: key = "wedding"
            case .outdoorActivity, .sports: key = "outdoor"
            case .commute: key = "commute"
            default:
                let level = structured.formalityLevel.flatMap { $0 == .unknown ? nil : $0 }
                    ?? structured.attireIntensity?.formalityLevel
                key = (level?.score ?? 0) >= 3 ||
                    (structured.requirements ?? []).contains(.polishedFootwear) ? "business" : ""
            }
        } else {
            key = norm(request.lifestyle.occasion)
        }
        let main=g.filter{[.top,.bottom,.onePiece,.outerwear].contains($0.role)}
        guard !main.isEmpty else{return []}
        if has(key,["见客户","面试","商务正装","client","interview","business"]) {
            let neutral=main.filter{has(norm($0.colorFamily ?? ""),["黑","白","灰","藏青","米","棕","navy","black","white","grey","beige"])}.count
            let collar=main.filter{!($0.collar ?? $0.neckline ?? "").isEmpty}.count
            let acc=g.filter{$0.role == .accessory}.count
            let observed=neutral+collar+(acc<=1 ? 1:0)
            guard observed>0 else{return []}
            return [evidence("occasion-client-interview-polish","occasion",.occasionFit,Double(70+min(3,observed)*8),0.62,main,
                ["neutralPieces=\(neutral)","recordedCollars=\(collar)","accessories=\(acc)"],"商务/面试参考中性色、规整领口与少量配饰；只评价已记录事实。")]
        }
        if has(key,["约会","见家长","date"]) {
            let soft=main.filter{has(norm($0.colorFamily ?? ""),["米","奶油","粉","雾蓝","驼","cream","beige","pink"])}
            guard !soft.isEmpty else{return []}
            return [evidence("occasion-date-soft-detail","occasion",.occasionFit,88,0.58,soft,
                soft.compactMap{$0.colorFamily},"约会/见家长有柔和色彩线索；保持干净自然，不必隆重。")]
        }
        if has(key,["婚礼","wedding"]) {
            guard main.allSatisfy({$0.colorFamily != nil}) else{return []}
            let all = main.allSatisfy{has(norm($0.colorFamily!),["白","黑","white","black"])}
            return [evidence("occasion-wedding-guest-colors","occasion",.occasionFit,all ? 48:88,0.72,main,
                main.compactMap{$0.colorFamily},"婚礼宾客避免整套全白或全黑，以免抢新人。")]
        }
        let venue = structuredVenue(request)
        let structuredOutdoorVenue = venue.map {
            $0.resolvedIndoorOutdoor == .outdoor || $0.resolvedIndoorOutdoor == .mixed
        } ?? false
        let legacyOutdoorVenue = venue == nil &&
            has(norm(request.lifestyle.venue ?? ""),["海边","户外","beach","outdoor"])
        if has(key,["海边","户外","beach","outdoor"]) || structuredOutdoorVenue || legacyOutdoorVenue {
            let breathable=g.filter{has(norm($0.fabric ?? ""),["棉","麻","亚麻","linen","cotton"])}
            if !breathable.isEmpty {
                return [evidence("occasion-outdoor-breathable","occasion",.occasionFit,90,0.66,breathable,
                    breathable.compactMap{$0.fabric},"户外/海边场景有已记录的棉麻透气材质。")]
            }
        }
        if has(key,["通勤","commute"]),let shoe=g.first(where:{$0.role == .shoes}),shoe.fitObservation != .unknown {
            return [evidence("occasion-commute-wearability","occasion",.practicality,shoe.fitObservation == .comfortable ? 92:58,0.72,[shoe],
                ["fitObservation=\(shoe.fitObservation.rawValue)"],"通勤鞋履使用已确认的合脚反馈参与评价。")]
        }
        return []
    }

    private static func appearance(_ profile:StylingAppearanceProfile?,_ garments:[StylingGarment],_ request:StylingRequest)->[StylingStyleBookEvidence] {
        guard let p=profile else{return []}
        var out:[StylingStyleBookEvidence]=[]
        if let face=p.faceShape {
            let k=norm(face)
            let advice:String?
            if k.contains("圆"){advice="圆脸可尝试头顶适度高度、两侧收束、侧分或长过下巴的层次。"}
            else if k.contains("方"){advice="方脸可尝试柔和弧度与卷度，避免发尾恰停在下颌的直线。"}
            else if k.contains("长"){advice="长脸可增加两侧蓬松度，尝试刘海或齐肩长度，避免头顶过高。"}
            else if k.contains("心形"){advice="心形脸可在下半部分增加柔和量感，参考锁骨发或内扣。"}
            else if k.contains("鹅蛋") || k.contains("椭圆"){advice="鹅蛋/椭圆脸可按场合选择利落或松弛发型，不强加限制。"}
            else{advice=nil}
            if let advice {
                out.append(evidence("appearance-face-shape-hair","hair",nil,nil,0.82,[],
                    ["faceShape=\(face)","hairLength=\(p.hairLength ?? "unknown")","hairTexture=\(p.hairTexture ?? "unknown")"],advice))
            }
        }
        if let tone=p.undertone,["warm","cool","neutral"].contains(norm(tone)) {
            let makeup:String
            switch norm(tone) {
            case "warm": makeup="暖肤色可参考珊瑚、砖红或暖棕豆沙唇，桃杏腮红与大地色眼影；金色金属可作协调选项。"
            case "cool": makeup="冷肤色可参考玫瑰、莓果或蓝调正红唇，粉调腮红与灰棕/玫瑰棕眼影；银色或白金可作协调选项。"
            default: makeup="中性肤色可在豆沙、裸粉与正红之间选择，并随服装冷暖调整。"
            }
            let upper=garments.contains{$0.isAccent && [.top,.outerwear,.onePiece].contains($0.role)}
            out.append(evidence(upper ? "appearance-makeup-balance-accent":"appearance-makeup-undertone","makeup",nil,nil,0.72,[],
                ["undertone=\(tone)","upperAccent=\(upper)"],makeup+(upper ? " 上半身已有亮色重点，妆容宜收住，只突出唇或眼一处。":"")))
        }
        if p.gender=="male" || p.finishingPreferences.contains("beard") {
            if let facial=p.facialHair,!facial.isEmpty {
                out.append(evidence("appearance-grooming-facial-hair","makeup",nil,nil,0.62,[],["facialHair=\(facial)"],
                    "男士/胡须护理可侧重保湿、防晒、眉毛整齐与胡须边缘修整；不要求彩妆。"))
            } else if p.gender=="male" {
                out.append(evidence("appearance-grooming-basic","makeup",nil,nil,0.58,[],["gender=male"],
                    "男士收尾可选择保湿、防晒、眉毛整理与润唇膏，不默认要求彩妆。"))
            }
        }
        if p.finishingPreferences.contains("hair"),let length=p.hairLength {
            let structured = structuredOccasion(request)
            let knownFormality = structured.flatMap { occasion -> StylingFormalityLevel? in
                if let level = occasion.formalityLevel, level != .unknown { return level }
                return occasion.attireIntensity?.formalityLevel
            }
            let formal: Bool
            if let knownFormality {
                formal = (knownFormality.score ?? 0) >= 3
            } else {
                formal = has(norm(request.lifestyle.occasion),["见客户","面试","商务正装","婚礼"])
            }
            let advice:String
            switch (norm(length),formal) {
            case ("long",true): advice="长发正式场合可选择低盘发或低马尾，整理碎发。"
            case ("long",false): advice="长发休闲场合可自然披发或松散低扎，保留轻松感。"
            case ("short",true): advice="短发正式场合可整理鬓角与发尾，保持干净利落。"
            case ("short",false): advice="短发可用少量造型产品整理纹理，避免过度定型。"
            default: advice="按当前发长和场合整理发型；缺少发质信息，不推断卷直或具体造型。"
            }
            out.append(evidence("appearance-hair-length-occasion","hair",nil,nil,0.58,[],
                ["hairLength=\(length)","occasion=\(structured?.resolvedCategory.rawValue ?? request.lifestyle.occasion)"],advice))
        }
        return out
    }
}


extension StylingStyleBookEvidence {
    /// Returns a copy with explicitly linked knowledge; no rule score or observed fact is changed.
    func attachingKnowledge(_ matches: [StylingKnowledgeMatchEvidence]) -> StylingStyleBookEvidence? {
        guard matches.allSatisfy({ match in
            !match.reference.relatedGarmentIDs.isEmpty
                && Set(match.reference.relatedGarmentIDs).isSubset(of: Set(garmentIDs))
        }) else { return nil }
        var copy = self
        copy.knowledgeEvidence = matches.isEmpty ? nil : matches
        return copy
    }
}
