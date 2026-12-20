import Foundation
import Testing
@testable import Sofu

@MainActor
struct EffectiveProfileTests {
    private func decode(_ json: String) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
    }

    @Test func missingValuesNeverConfirmSizingDefaults() throws {
        let empty = try decode("{}")
        #expect(empty.bust == 84 && empty.waist == 66 && empty.hips == 90)
        #expect(empty.measured.isEmpty)
        let partial = try decode(#"{"bust":88,"waist":null,"measured":["bust","waist","hips","arm"]}"#)
        #expect(partial.measured == ["bust", "arm"])
    }

    @Test func legacyAndExplicitMeasurementEvidenceStayDistinct() throws {
        let old = try decode(#"{"bust":84,"waist":66,"hips":90}"#)
        #expect(old.effective.bust == 84 && old.effective.waist == 66 && old.effective.hips == 90)
        let estimated = try decode(#"{"bust":88,"waist":70,"hips":92,"measured":[]}"#)
        #expect(estimated.effective.bust == nil && estimated.effective.waist == nil && estimated.effective.hips == nil)
        let partial = try decode(#"{"waist":70}"#)
        let restored = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(partial))
        #expect(restored.effective.bust == nil && restored.effective.waist == 70 && restored.effective.hips == nil)
    }

    @Test func manualOverridesResolveIndependently() throws {
        var profile = try decode(#"{"portraitInfo":{"faceShape":"圆脸","hair":"短发","hairLength":"short","body":"肩线平直","undertone":"warm"}}"#)
        profile.faceShapeManual = "方脸"
        let corrected = profile.directionPortrait
        #expect(corrected.contains("脸型方脸") && !corrected.contains("圆脸"))
        profile.portraitInfo?.faceShape = "长脸"
        #expect(profile.directionPortrait == corrected)
        profile.portraitInfo?.faceShape = "圆脸"
        #expect(profile.effective.manualFace && profile.effective.faceShape == "方脸")
        #expect(profile.effective.undertone == "warm")
        profile.skinTone = "neutral"
        profile.faceShapeManual = nil
        #expect(profile.effective.undertone == "neutral")
        #expect(!profile.effective.manualFace && profile.effective.faceShape == "圆脸")
        #expect(profile.portraitInfo?.undertone == "warm")
        #expect(profile.directionPortrait.contains("脸型圆脸"))
        #expect(profile.directionPortrait.contains("肤色冷暖 neutral"))
        #expect(profile.directionPortrait != corrected)
        profile.portraitInfo = nil
        profile.faceShapeManual = "方脸"
        #expect(profile.directionPortrait.contains("脸型方脸"))
        profile.faceShapeManual = nil
        #expect(!profile.directionPortrait.contains("方脸"))
    }

    @Test func observedTraitsNeverBecomeMeasurementsOrChoices() {
        var profile = Profile()
        profile.portraitInfo = PortraitInfo(faceShape: "未知", hair: "齐肩微卷", hairLength: "medium",
                                            body: "肩线平直", undertone: "unknown")
        profile.skinTone = "unsure"
        profile.faceShapeManual = "  "
        #expect(profile.skin == "neutral" && profile.effective.undertone == nil)
        #expect(!profile.effective.manualFace && profile.effective.faceShape == nil)
        #expect(profile.effective.observedBody == "肩线平直")
        #expect(profile.effective.bust == nil && profile.effective.waist == nil && profile.effective.hips == nil)
        #expect(profile.effective.selectedStyle == nil)
        profile.styleChoice = "低马尾"
        #expect(profile.effective.selectedStyle == "低马尾")
        #expect(profile.effective.observedHair == "齐肩微卷")
        profile.hairTexture = "wavy"
        #expect(profile.directionHair == "齐肩微卷")
        profile.portraitInfo?.hair = "未知"
        #expect(profile.directionHair == "wavy")
        profile.hairLength = " short "
        #expect(profile.directionHair == "short、wavy")
        profile.hairTexture = " "
        profile.hairLength = "unsure"
        #expect(profile.directionHair == "未填")
    }

    @Test func unreadableReferenceDoesNotMakeNewPortraitHistorical() throws {
        var p = Profile()
        let first = "file:body-12345678.jpg"
        let unreadable = "file:body-87654321.jpg"
        let third = "file:body-11111111.jpg"
        p.bodyPhotos = [first, unreadable, third]
        p.portraitFace = "file:pface-12345678.jpg"
        p.faceStamp = .init(day: "2026-12-17", output: "file:pface-12345678.jpg",
                            sources: [first, third], requestedSources: p.bodyPhotos)

        p = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        #expect(p.faceStamp?.sourceIDs == ["local:body-12345678.jpg", "local:body-11111111.jpg"])
        #expect(p.faceStamp?.requestedSourceIDs?.count == 3)
        #expect(p.portraitResult(body: false, available: { _ in true }).current)
        let storedStamp = try JSONEncoder().encode(p.faceStamp)
        #expect(!String(decoding: storedStamp, as: UTF8.self).contains("file:"))
        p.bodyPhotos = [third, unreadable, first]
        #expect(!p.portraitResult(body: false, available: { _ in true }).current)
        p.bodyPhotos = [first, third]
        #expect(!p.portraitResult(body: false, available: { _ in true }).current)
    }

    @Test func portraitDatesBelongToSavedResultsOnly() throws {
        var p = try decode(#"{"portraitDate":"old","portraitBody":"body","bodyPhotos":["file:body-12345678.jpg"]}"#)
        let legacy = p.portraitResult(body: true) { _ in true }
        #expect(legacy.ref == "body" && !legacy.current && legacy.detail.contains("未知"))
        p.portraitFace = "face"
        p.faceStamp = .init(day: "2026-04-01", output: "face", sources: p.bodyPhotos)
        p = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        let missing = p.portraitResult(body: false) { _ in false }
        #expect(missing.ref == nil && !missing.current)
        let face = p.portraitResult(body: false) { _ in true }
        #expect(face.current && face.detail.contains("2026-04-01"))
        #expect(p.bodyStamp == nil)
        p.bodyPhotos = ["new"]
        #expect(!p.portraitResult(body: false, available: { _ in true }).current)
        p.portraitFace = "other"
        #expect(p.portraitResult(body: false, available: { _ in true }).detail.contains("未知"))
    }
}
