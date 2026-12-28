import PhotosUI
import SwiftUI

/// Only user-approved regions enter the existing batch review.
struct GarmentRegions: View {
    let worn: Bool
    let accept: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var crops: [UIImage] = []
    @State private var camera = false
    @State private var busy = false
    @State private var selection = CGRect.zero
    @State private var message = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(worn ? "根据姿态建议裁剪区域，可能包含多件或身体。请删除不合适的图，在原图上重新框选。" : "建议平铺 3–6 件，彼此留空。检查分件结果，漏掉的可拖动框选。")
                    HStack {
                        Button("拍照") { camera = true }
                        Spacer()
                        PhotosPicker("从相册选", selection: $photo, matching: .images)
                    }.frame(minHeight: 48).disabled(busy)
                    if busy { ProgressView() }
                    if let source {
                        Image(uiImage: source).resizable().scaledToFit()
                            .overlay {
                                GeometryReader { proxy in
                                    Rectangle().fill(.clear).contentShape(Rectangle())
                                        .overlay(alignment: .topLeading) {
                                            Rectangle().stroke(.white, lineWidth: 2)
                                                .frame(width: selection.width, height: selection.height)
                                                .offset(x: selection.minX, y: selection.minY)
                                        }
                                        .gesture(DragGesture().onChanged { drag in
                                            selection = CGRect(x: drag.startLocation.x, y: drag.startLocation.y,
                                                width: drag.translation.width, height: drag.translation.height).standardized
                                        }.onEnded { _ in
                                            defer { selection = .zero }
                                            guard crops.count < BatchAddView.maxPhotos, let cg = source.cgImage,
                                                  proxy.size.width > 0, proxy.size.height > 0 else { return }
                                            let box = selection.intersection(CGRect(origin: .zero, size: proxy.size))
                                            guard box.width >= 24, box.height >= 24 else { return }
                                            let pixels = box.applying(CGAffineTransform(scaleX: CGFloat(cg.width) / proxy.size.width,
                                                                                      y: CGFloat(cg.height) / proxy.size.height))
                                            if let cut = cg.cropping(to: pixels.integral) { crops.append(UIImage(cgImage: cut)) }
                                        })
                                }
                            }
                            .disabled(busy)
                    }
                    if !message.isEmpty { Text(message) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))]) {
                        ForEach(crops.indices, id: \.self) { i in
                            Image(uiImage: crops[i]).resizable().scaledToFit()
                                .overlay(alignment: .topTrailing) {
                                    Button { crops.remove(at: i) } label: {
                                        Image(systemName: "minus.circle.fill").frame(width: 44, height: 44)
                                    }.accessibilityLabel("移除第\(i + 1)件")
                                }
                        }
                    }
                    Button("核对这 \(crops.count) 件") { accept(crops); dismiss() }
                        .buttonStyle(PrimaryButtonStyle()).disabled(crops.isEmpty || busy)
                    Text("只处理上面保留的图片。已授权时每件会进行一次 AI 识别。").font(.footnote)
                }.padding(16)
            }
            .navigationTitle(worn ? "框选衣物" : "平铺分件")
            .toolbar { Button("取消") { dismiss() } }
            .fullScreenCover(isPresented: $camera) {
                CameraSheet(title: "拍摄衣物", confirmLabel: "用这张", preferFront: false) { shot in
                    busy = true
                    Task { await prepare(shot) }
                }
            }
            .onChange(of: photo) { _, value in
                guard let value else { return }
                busy = true
                crops = []
                source = nil
                Task {
                    guard let data = try? await value.loadTransferable(type: Data.self),
                          let image = ImageCache.downsampled(data) else {
                        message = "读取失败，请重新选择"; busy = false; return
                    }
                    await prepare(image)
                }
            }
        }
    }

    private func prepare(_ image: UIImage) async {
        let normalized = Cutout.normalized(image, maxEdge: 1600)
        crops = []
        selection = .zero
        source = normalized
        if worn {
            crops = await WornRegions.suggest(normalized)
        } else {
            crops = await Cutout.separate(normalized)
        }
        message = crops.isEmpty ? "请在图上拖动框选单件，或重新拍摄。" : "移除分错或重复的图片，再继续。"
        busy = false
    }
}
