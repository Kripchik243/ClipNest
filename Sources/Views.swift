import SwiftUI
import AVKit
import UniformTypeIdentifiers

extension Color {
    static let nestBackground = Color(hex: "101116")
    static let nestPanel = Color(hex: "181A22")
    static let nestElevated = Color(hex: "222530")
    static let nestAccent = Color(hex: "B8A2FF")
    static let nestMuted = Color(hex: "8D91A3")
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.white.opacity(0.05))
            HStack(spacing: 0) {
                SourceSidebar().frame(width: 272)
                Divider().overlay(Color.white.opacity(0.05))
                PreviewPanel().frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().overlay(Color.white.opacity(0.05))
                InspectorPanel().frame(width: 326)
            }
            footer
        }
        .background(Color.nestBackground)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .tint(.nestAccent)
        .frame(minWidth: 1060, minHeight: 740)
        .onChange(of: model.project) { old, _ in model.projectChanged(from: old) }
        .alert("ClipNest", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("Понятно", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL, !model.busy else { return false }
            if url.pathExtension == "clipnest" { model.openProject(url) } else { model.importSource(url) }
            return true
        }
    }
    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [.nestAccent, Color(hex: "6C55CB")], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "scissors").font(.system(size: 23, weight: .semibold)).foregroundStyle(Color.nestBackground)
            }.frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("ClipNest").font(.system(size: 23, weight: .bold, design: .rounded))
                Text("ИСТОРИИ В ВЕРТИКАЛЬНОМ ФОРМАТЕ").font(.system(size: 9, weight: .medium)).tracking(1.4).foregroundStyle(Color.nestMuted)
            }
            Spacer()
            Label("На вашем Mac", systemImage: "lock.shield").font(.system(size: 11)).foregroundStyle(Color.nestMuted)
                .padding(.horizontal, 12).padding(.vertical, 7).background(Color.nestPanel, in: Capsule())
            Button { model.saveAs() } label: { Image(systemName: "square.and.arrow.down").font(.system(size: 15)) }.buttonStyle(.plain).help("Сохранить проект").disabled(!model.hasSource || model.busy).padding(.horizontal, 8)
            Button(action: model.exportSelected) {
                Label("Экспорт 9:16", systemImage: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.nestBackground)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(Color.nestAccent, in: RoundedRectangle(cornerRadius: 9))
            }.buttonStyle(.plain).opacity(model.selectedClip == nil || model.busy ? 0.4 : 1)
                .disabled(model.selectedClip == nil || model.busy)
            Button(action: model.exportAll) {
                Image(systemName: "square.stack").font(.system(size: 14)).foregroundStyle(Color.nestAccent).padding(8)
            }.buttonStyle(.plain).help("Экспортировать все моменты").disabled(model.selectedClip == nil || model.busy)

        }.padding(.horizontal, 22).padding(.vertical, 16)
    }
    private var footer: some View {
        VStack(spacing: 0) {
            if model.busy { ProgressView(value: model.progress).progressViewStyle(.linear).tint(.nestAccent).frame(height: 3) }
            HStack(spacing: 9) {
                Circle().fill(model.busy ? Color.nestAccent : Color(hex: "80DDB5")).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.status).font(.system(size: 11, weight: .medium))
                    Text(model.detail).font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineLimit(1)
                }
                Spacer()
                if model.busy { Button("Отменить", action: model.cancel).buttonStyle(.bordered).controlSize(.small) }
                else if model.lastExport != nil { Button("Показать результат", action: model.revealExport).buttonStyle(.bordered).controlSize(.small) }
                Text("1080 × 1920 · MP4").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.nestMuted)
            }.padding(.horizontal, 22).padding(.vertical, 11)
        }.background(Color.nestPanel)
    }
}

struct SectionLabel: View {
    var title: String
    var number: String
    var body: some View {
        HStack(spacing: 7) {
            Text(number).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(Color.nestAccent)
                .frame(width: 20, height: 20).background(Color.nestAccent.opacity(0.11), in: RoundedRectangle(cornerRadius: 5))
            Text(title).font(.system(size: 12, weight: .semibold))
        }
    }
}

struct SourceSidebar: View {
    @EnvironmentObject var model: AppModel
    @State private var linkVisible = false
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            SectionLabel(title: "Исходное видео", number: "01")
            VStack(spacing: 10) {
                Button(action: model.chooseSource) {
                    VStack(spacing: 9) {
                        Image(systemName: model.hasSource ? "film.stack" : "arrow.up.doc").font(.system(size: 25, weight: .light)).foregroundStyle(Color.nestAccent)
                        Text(model.hasSource ? model.project.sourceName : "Перетащите видео сюда").font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
                        Text(model.hasSource ? "\(clockText(model.project.duration)) · \(model.project.width) × \(model.project.height)" : "или выберите файл на Mac").font(.system(size: 10)).foregroundStyle(Color.nestMuted)
                    }.frame(maxWidth: .infinity).padding(.vertical, 21).padding(.horizontal, 12)
                    .background(Color.nestAccent.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.nestAccent.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }.buttonStyle(.plain).disabled(model.busy)
                Button { withAnimation { linkVisible.toggle() } } label: { Label("Ссылка YouTube / Twitch", systemImage: "link").font(.system(size: 11)).frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large).disabled(model.busy)
                if linkVisible {
                    VStack(spacing: 8) {
                        TextField("https://…", text: $model.inputLink).textFieldStyle(.roundedBorder).font(.system(size: 11)).onSubmit(model.importLink)
                        Button("Загрузить видео", action: model.importLink).buttonStyle(.borderedProminent).controlSize(.small).disabled(model.inputLink.isEmpty || model.busy)
                        Text("Публичные видео, записи и клипы").font(.system(size: 9)).foregroundStyle(Color.nestMuted)
                    }
                }
            }
            VStack(spacing: 11) {
                HStack { Text("Язык речи"); Spacer(); Picker("Язык", selection: $model.language) { Text("Русский").tag("ru"); Text("English").tag("en"); Text("Авто").tag("auto") }.labelsHidden().frame(width: 113) }
                HStack { Text("Длина момента"); Spacer(); Picker("Длина", selection: $model.targetLength) { Text("20 сек").tag(20.0); Text("30 сек").tag(30.0); Text("40 сек").tag(40.0); Text("60 сек").tag(60.0) }.labelsHidden().frame(width: 96) }
                Stepper(value: $model.clipCount, in: 1...20) { HStack { Text("Моментов до"); Spacer(); Text("\(model.clipCount)").monospacedDigit().foregroundStyle(Color.nestAccent) } }
            }.font(.system(size: 11)).disabled(model.busy)
            Button(action: model.analyze) {
                Label(model.project.captions.isEmpty ? "Найти моменты" : "Пересоздать нарезки", systemImage: "sparkles").font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.hasSource || model.busy)
            Divider().padding(.vertical, 2)
            HStack {
                SectionLabel(title: "Моменты", number: "02")
                Spacer()
                Text("\(model.project.clips.count)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.nestMuted)
                Button(action: model.addManualClip) { Image(systemName: "plus") }.buttonStyle(.plain).help("Добавить фрагмент вручную").disabled(!model.hasSource || model.busy)
            }
            if model.project.clips.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Здесь будут ваши нарезки").font(.system(size: 11, weight: .medium))
                    Text("Программа распознает речь и предложит активные фрагменты.").font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineSpacing(3)
                }.padding(.vertical, 7)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(model.project.clips.enumerated()), id: \.element.id) { index, clip in
                            ClipRow(clip: clip, index: index, selected: model.selectedClipID == clip.id).onTapGesture { model.selectClip(clip.id) }.disabled(model.busy)
                        }
                    }
                }
            }
            Menu {
                Button("Открыть проект…", action: model.openProjectPanel)
                if !model.recentProjects.isEmpty {
                    Divider()
                    ForEach(model.recentProjects, id: \.self) { path in
                        Button(model.recentNames[path] ?? URL(fileURLWithPath: path).lastPathComponent) { model.openProject(URL(fileURLWithPath: path)) }
                    }
                }
            } label: { Label("Открыть проект", systemImage: "folder").font(.system(size: 10)).foregroundStyle(Color.nestMuted) }.menuStyle(.borderlessButton).disabled(model.busy)
        }.padding(19).background(Color.nestPanel.opacity(0.5))
    }
}

struct ClipRow: View {
    let clip: Clip
    let index: Int
    let selected: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(String(format: "%02d", index + 1)).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(selected ? Color.nestAccent : Color.nestMuted)
                .frame(width: 28, height: 38).background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 6) {
                Text(clip.title).font(.system(size: 11, weight: .medium)).lineLimit(2)
                HStack(spacing: 4) {
                    Text("\(clockText(clip.start))–\(clockText(clip.end))")
                    Spacer(minLength: 0)
                    if clip.score > 0 { Image(systemName: "waveform").foregroundStyle(Color.nestAccent); Text("\(Int(clip.score))").foregroundStyle(Color.nestAccent) }
                }.font(.system(size: 9, design: .monospaced)).foregroundStyle(Color.nestMuted)
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.nestAccent.opacity(0.10) : Color.nestElevated.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? Color.nestAccent.opacity(0.5) : Color.clear, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

final class PlayerHostView: NSView {
    let videoLayer = AVPlayerLayer()
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); wantsLayer = true; videoLayer.videoGravity = .resizeAspect; layer?.addSublayer(videoLayer) }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); videoLayer.frame = bounds }
}
struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> PlayerHostView { let view = PlayerHostView(); view.videoLayer.player = player; return view }
    func updateNSView(_ view: PlayerHostView, context: Context) { view.videoLayer.player = player }
}

struct CaptionOverlay: View {
    let caption: Caption
    let style: SubtitleStyle
    let time: Double
    let canvas: CGSize
    private var styledText: AttributedString {
        var result = AttributedString()
        let words = caption.timedWords
        for (i, word) in words.enumerated() {
            var part = AttributedString((i > 0 ? " " : "") + (style.uppercase ? word.text.uppercased() : word.text))
            part.foregroundColor = Color(hex: style.karaoke && time >= word.start && time < word.end ? style.highlight : style.color)
            result.append(part)
        }
        return result
    }
    var body: some View {
        let outline = max(0, style.outline * canvas.width / 1080)
        Text(styledText).font(.custom("Arial-BoldMT", size: style.fontSize * canvas.width / 1080))
            .multilineTextAlignment(.center).lineSpacing(0).fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black, radius: 0, x: outline, y: outline)
            .shadow(color: .black, radius: 0, x: -outline, y: -outline)
            .shadow(color: .black, radius: 0, x: outline, y: -outline)
            .shadow(color: .black, radius: 0, x: -outline, y: outline)
            .frame(width: canvas.width * 0.92)
            .position(x: canvas.width * style.x, y: canvas.height * style.y)
            .allowsHitTesting(false)
    }
}

struct PreviewPanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Предпросмотр").font(.system(size: 14, weight: .semibold))
                    Text(model.selectedClip.map { "\(clockText($0.duration)) · \($0.reason)" } ?? "Ваш следующий Short начинается здесь").font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineLimit(1)
                }
                Spacer()
                Text("9:16").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color.nestAccent).padding(.horizontal, 9).padding(.vertical, 5).background(Color.nestAccent.opacity(0.1), in: Capsule())
            }
            GeometryReader { geometry in
                let height = min(geometry.size.height, (geometry.size.width - 28) * 16 / 9)
                let width = height * 9 / 16
                ZStack {
                    RoundedRectangle(cornerRadius: 17).fill(Color.black).shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                    if model.previewURL != nil {
                        PlayerSurface(player: model.player)
                        if model.project.style.enabled, let caption = model.currentCaption {
                            CaptionOverlay(caption: caption, style: model.project.style, time: model.sourceTime, canvas: CGSize(width: width, height: height))
                        }
                    } else {
                        EmptyPreview()
                    }
                    if model.previewDirty {
                        VStack { HStack { Spacer(); Label("Кадр изменён", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 9)).padding(7).background(.black.opacity(0.75), in: Capsule()) }; Spacer() }.padding(12)
                    }
                }
                .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.09), lineWidth: 1))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            playback
            if let clip = model.selectedClip { ClipRangeEditor(clip: clip) }
            HStack {
                Label("Цвет и текст — в реальном времени", systemImage: "textformat").font(.system(size: 9)).foregroundStyle(Color.nestMuted)
                Spacer()
                Button(action: model.refreshPreview) { Label("Обновить кадр", systemImage: "arrow.clockwise").font(.system(size: 10)) }.buttonStyle(.borderless).disabled(model.selectedClip == nil || model.busy)
            }
        }.padding(.horizontal, 25).padding(.top, 20).padding(.bottom, 17)
    }
    private var playback: some View {
        HStack(spacing: 12) {
            Button(action: model.togglePlayback) { Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.system(size: 15)).frame(width: 29, height: 29).background(Color.nestElevated, in: Circle()) }.buttonStyle(.plain).disabled(model.previewURL == nil || model.busy)
            Text(clockText(model.currentTime)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.nestMuted).frame(width: 36)
            Slider(value: Binding(get: { min(max(0, model.currentTime), max(0.1, model.selectedClip?.duration ?? 1)) }, set: { model.seek($0) }), in: 0...max(0.1, model.selectedClip?.duration ?? 1)).controlSize(.small).disabled(model.previewURL == nil || model.busy)
            Text(clockText(model.selectedClip?.duration ?? 0)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.nestMuted)
        }
    }
}

struct EmptyPreview: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "29243D"), Color(hex: "15151E"), Color(hex: "242139")], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 46, weight: .ultraLight)).foregroundStyle(Color.nestAccent.opacity(0.7))
                VStack(spacing: 8) {
                    Text("БОЛЬШОЕ ВИДЕО.").foregroundStyle(.white)
                    Text("ЯРКИЕ МОМЕНТЫ.").foregroundStyle(Color.nestAccent)
                }.font(.system(size: 19, weight: .black, design: .rounded))
                Text("Загрузите исходник, чтобы\nсоздать первую нарезку").font(.system(size: 11)).foregroundStyle(Color.nestMuted).multilineTextAlignment(.center).lineSpacing(4)
                Spacer()
                HStack(spacing: 4) { ForEach(0..<28) { i in Capsule().fill(Color.nestAccent.opacity(0.15 + Double(i % 4) * 0.08)).frame(width: 3, height: CGFloat([9, 22, 14, 30, 18, 12, 26][i % 7])) } }.frame(height: 36).padding(.bottom, 40)
            }.padding(.horizontal, 15)
        }
    }
}

struct ClipRangeEditor: View {
    @EnvironmentObject var model: AppModel
    let clip: Clip
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "scissors").foregroundStyle(Color.nestMuted)
            Text("Начало").foregroundStyle(Color.nestMuted)
            TextField("сек", value: Binding(get: { clip.start }, set: { model.updateClipRange(start: $0) }), format: .number.precision(.fractionLength(1))).frame(width: 63)
            Text("Конец").foregroundStyle(Color.nestMuted)
            TextField("сек", value: Binding(get: { clip.end }, set: { model.updateClipRange(end: $0) }), format: .number.precision(.fractionLength(1))).frame(width: 63)
            Text("сек").foregroundStyle(Color.nestMuted)
            Spacer(minLength: 0)
            Button(action: model.deleteSelectedClip) { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Color.nestMuted).help("Удалить фрагмент")
        }.font(.system(size: 10)).textFieldStyle(.roundedBorder).padding(10).background(Color.nestPanel, in: RoundedRectangle(cornerRadius: 8)).disabled(model.busy)
    }
}
