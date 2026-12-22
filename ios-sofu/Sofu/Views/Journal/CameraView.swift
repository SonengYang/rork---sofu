import SwiftUI
import AVFoundation
import UIKit

final class CameraModel: NSObject, AVCapturePhotoCaptureDelegate {
    enum Status { case unknown, ready, denied, noDevice }

    nonisolated let session = AVCaptureSession()
    nonisolated private let output = AVCapturePhotoOutput()
    nonisolated private let queue = DispatchQueue(label: "sofu.camera")
    var status: Status = .unknown
    var onPhoto: ((UIImage) -> Void)?
    var onStatus: ((Status) -> Void)?
    var preferFront = true

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if granted { self.configure() } else { self.update(.denied) }
                }
            }
        default:
            update(.denied)
        }
    }

    private func update(_ s: Status) {
        status = s
        onStatus?(s)
    }

    private func configure() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video, position: .unspecified)
        let devices = discovery.devices
        let first: AVCaptureDevice.Position = preferFront ? .front : .back
        let second: AVCaptureDevice.Position = preferFront ? .back : .front
        let device = devices.first { $0.position == first } ?? devices.first { $0.position == second } ?? devices.first
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else {
            update(.noDevice)
            return
        }
        let session = self.session
        let output = self.output
        queue.async {
            session.beginConfiguration()
            session.sessionPreset = .photo
            if session.canAddInput(input) { session.addInput(input) }
            if session.canAddOutput(output) { session.addOutput(output) }
            session.commitConfiguration()
            session.startRunning()
        }
        update(.ready)
    }

    func stop() {
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    func capture() {
        let output = self.output
        queue.async {
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation() else { return }
        Task { @MainActor in
            if let image = ImageCache.downsampled(data) { self.onPhoto?(image) }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// 任务八：拍照时按所选品类显示的引导类型（只影响取景辅助线，不影响识别和保存）。
enum CaptureGuideKind: String, CaseIterable, Identifiable {
    case topOuter, bottom, shoes, jewelry, bag, glasses, watch, belt, hat

    var id: String { rawValue }

    var label: String {
        switch self {
        case .topOuter: "上衣/外套"
        case .bottom: "下装"
        case .shoes: "鞋子"
        case .jewelry: "戒指/耳环/项链"
        case .bag: "包包"
        case .glasses: "眼镜"
        case .watch: "手表"
        case .belt: "皮带"
        case .hat: "帽子"
        }
    }

    /// 取景时的品类提示（原文案）。
    var hint: String {
        switch self {
        case .topOuter: "领口对齐上方虚线，下摆对齐下方虚线。如果衣服太长，下摆穿过下方虚线即可。"
        case .bottom: "腰头对齐上方虚线，裤脚/裙摆对齐下方虚线。"
        case .shoes: "请平放鞋子，拍侧正面。AI 需要识别鞋头和鞋底厚度。"
        case .jewelry: "把戒指/耳环放进框内，或放一枚硬币作为大小参照。请平铺防反光。"
        case .bag: "请正面平放或挂起拍摄，确保能看清包型和肩带长度。"
        case .glasses: "请正对镜头平铺，避开反光，AI 需要识别框型（方圆/粗细）。"
        case .watch: "表盘正对平放，确认表带材质（钢/皮/树脂）。"
        case .belt: "请把皮带盘成一个圈平铺，重点拍摄皮带扣的形状。"
        case .hat: "请俯拍或 45 度角拍摄，展示帽顶高度和帽檐宽度。"
        }
    }

    /// 衣服类通用提示。
    static let genericHint = "请平铺在纯色背景（床单/地板）上，避开强光源防止反光（如缎面/皮革）。"

    /// 叠加在预览层上的辅助线/辅助框形状。
    var overlayKind: OverlayKind {
        switch self {
        case .topOuter, .bottom: .twoLines
        case .jewelry: .coinCircle
        case .belt: .largeCircle
        default: .frame
        }
    }

    enum OverlayKind { case twoLines, coinCircle, largeCircle, frame }
}

/// 预览层上的半透明辅助线：上下虚线、硬币圆框或取景框。
struct CameraGuideOverlay: View {
    var kind: CaptureGuideKind

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let line = Palette.canvas.opacity(0.85)
            let dash = StrokeStyle(lineWidth: 1.5, dash: [7, 5])
            ZStack {
                switch kind.overlayKind {
                case .twoLines:
                    ForEach([0.22, 0.78], id: \.self) { y in
                        Path { p in
                            p.move(to: CGPoint(x: 16, y: h * y))
                            p.addLine(to: CGPoint(x: w - 16, y: h * y))
                        }
                        .stroke(line, style: dash)
                    }
                case .coinCircle:
                    Circle().strokeBorder(line, style: dash)
                        .frame(width: 96, height: 96)
                        .position(x: w / 2, y: h / 2)
                    Circle().strokeBorder(line.opacity(0.5), style: dash)
                        .frame(width: 36, height: 36)
                        .position(x: w / 2, y: h / 2)
                case .largeCircle:
                    Circle().strokeBorder(line, style: dash)
                        .frame(width: min(w, h) * 0.62, height: min(w, h) * 0.62)
                        .position(x: w / 2, y: h / 2)
                case .frame:
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(line, style: dash)
                        .padding(.horizontal, 26)
                        .padding(.vertical, h * 0.16)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct CameraSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var title = "今天这身"
    var confirmLabel = "存进图鉴"
    var preferFront = true
    /// 拍单品时显示拍摄角度图例。
    var guide = false
    /// 任务八：选了品类时，在预览层叠加对应辅助线（优先于旧图例）。
    var guideKind: CaptureGuideKind? = nil
    var onCapture: (UIImage) -> Void
    @State private var model = CameraModel()
    @State private var status: CameraModel.Status = .unknown
    @State private var shot: UIImage?
    @State private var flash = false

    var body: some View {
        ZStack {
            Color(hex: 0x141412).ignoresSafeArea()
            VStack(spacing: 20) {
                HStack {
                    Button("取消") { dismiss() }
                    Spacer()
                    Text(title).font(.serif(18))
                    Spacer()
                    Text("取消").hidden()
                }
                .foregroundStyle(Palette.canvas)
                .padding(.horizontal, Layout.margin)
                .padding(.top, 8)

                Group {
                    if let shot {
                        Image(uiImage: shot).resizable().scaledToFill()
                    } else {
                        switch status {
                        case .ready:
                            CameraPreview(session: model.session)
                        case .denied:
                            message("没有相机权限", "到“设置”里打开相机，才能用相机拍照。", action: "打开设置") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                        case .noDevice:
                            message("没有找到相机", "这台设备暂时没有可用的相机。", action: nil, run: {})
                        case .unknown:
                            ProgressView().tint(Palette.canvas)
                        }
                    }
                }
                .aspectRatio(3 / 4, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                .overlay(Color.white.opacity(flash ? 0.7 : 0).allowsHitTesting(false))
                .overlay {
                    if let guideKind, shot == nil, status == .ready {
                        CameraGuideOverlay(kind: guideKind)
                    }
                }
                .padding(.horizontal, Layout.margin)

                Spacer()

                if let guideKind, shot == nil, status == .ready {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(guideKind.hint)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.canvas)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(CaptureGuideKind.genericHint)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.canvas.opacity(0.65))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Layout.margin)
                    .padding(.bottom, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(guideKind.hint)
                } else if guide, shot == nil, status == .ready {
                    ShotGuide()
                        .padding(.horizontal, 6)
                        .padding(.bottom, 10)
                }

                if let shot {
                    HStack(spacing: 12) {
                        Button("重拍") { self.shot = nil }
                            .buttonStyle(OutlineButtonStyle())
                        Button(confirmLabel) {
                            onCapture(shot)
                            dismiss()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    .padding(.horizontal, Layout.margin)
                } else if status == .ready {
                    Button {
                        withAnimation(.easeOut(duration: 0.08)) { flash = true }
                        withAnimation(.easeIn(duration: 0.3).delay(0.08)) { flash = false }
                        model.capture()
                    } label: {
                        Circle().strokeBorder(Palette.canvas, lineWidth: 4)
                            .frame(width: 76, height: 76)
                            .overlay(Circle().fill(Palette.canvas).padding(8))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("拍照")
                    .sensoryFeedback(.impact, trigger: flash) { _, new in new }
                }
            }
            .padding(.bottom, 24)
            .readableColumn()
        }
        .onAppear {
            model.onStatus = { status = $0 }
            model.onPhoto = { shot = $0 }
            model.preferFront = preferFront
            model.start()
        }
        .onDisappear { model.stop() }
    }

    private func message(_ title: String, _ body: String, action: String?, run: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "camera").font(.system(size: 30, weight: .light))
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(body).font(.system(size: 14)).multilineTextAlignment(.center).opacity(0.7)
            if let action {
                Button(action, action: run)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 18).frame(height: 40)
                    .background(Capsule().strokeBorder(Palette.canvas.opacity(0.5)))
            }
        }
        .foregroundStyle(Palette.canvas)
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x22211E))
    }
}
