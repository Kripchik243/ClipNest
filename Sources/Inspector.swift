import SwiftUI

struct InspectorPanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionLabel(title: "Редактор", number: "03")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SmallLabel(text: "НАЗВАНИЕ КЛИПА")
                    Spacer()
                    Button(action: model.generateSelectedTitle) { Image(systemName: "sparkles").font(.system(size: 12)) }
                        .buttonStyle(.borderless).help("Создать название по содержанию фрагмента")
                        .disabled(model.selectedClip == nil || model.busy)
                }
                TextField("Название клипа", text: Binding(get: { model.selectedClip?.title ?? "" }, set: model.updateSelectedTitle), axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .medium)).lineLimit(1...3)
                    .padding(10).background(Color.nestElevated, in: RoundedRectangle(cornerRadius: 8))
                    .disabled(model.selectedClip == nil || model.busy)
                Text("По речи в клипе · можно изменить вручную").font(.system(size: 9)).foregroundStyle(Color.nestMuted)
            }
            Picker("Редактор", selection: $model.activeInspector) {
                Text("Стиль").tag(0); Text("Текст").tag(1); Text("Кадр").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            Group {
                switch model.activeInspector {
                case 1: CaptionEditor()
                case 2: FramingEditor()
                default: StyleEditor()
                }
            }.disabled(model.busy)
        }.padding(18).background(Color.nestPanel.opacity(0.5))
    }
}

struct StyleEditor: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Toggle("Субтитры в видео", isOn: $model.project.style.enabled).font(.system(size: 12, weight: .medium))
                VStack(alignment: .leading, spacing: 10) {
                    SmallLabel(text: "БЫСТРЫЕ СТИЛИ")
                    HStack(spacing: 7) {
                        preset("В примере", color: .yellow) { model.project.style = SubtitleStyle() }
                        preset("Чистый", color: .white) {
                            model.project.style = SubtitleStyle(); model.project.style.karaoke = false; model.project.style.uppercase = false; model.project.style.fontSize = 46; model.project.style.y = 0.84
                        }
                        preset("Акцент", color: .nestAccent) {
                            model.project.style = SubtitleStyle(); model.project.style.highlight = "B8A2FF"; model.project.style.fontSize = 58; model.project.style.outline = 4
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SmallLabel(text: "ЦВЕТ")
                    ColorPicker("Основной текст", selection: Binding(get: { Color(hex: model.project.style.color) }, set: { model.project.style.color = $0.hexString }), supportsOpacity: false)
                    ColorPicker("Текущее слово", selection: Binding(get: { Color(hex: model.project.style.highlight) }, set: { model.project.style.highlight = $0.hexString }), supportsOpacity: false)
                    HStack(spacing: 8) {
                        ForEach(["FFFFFF", "FFE100", "B8A2FF", "80DDB5", "FF886B", "61C8FF"], id: \.self) { hex in
                            Button { model.project.style.highlight = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 23, height: 23).overlay(Circle().stroke(model.project.style.highlight == hex ? Color.white : Color.clear, lineWidth: 2).padding(-3))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.top, 5)
                }.font(.system(size: 11))
                Divider()
                VStack(alignment: .leading, spacing: 15) {
                    SmallLabel(text: "РАЗМЕР И ПОЛОЖЕНИЕ")
                    ValueSlider(title: "Размер", value: $model.project.style.fontSize, range: 24...100, unit: "px", multiplier: 1)
                    ValueSlider(title: "По горизонтали", value: $model.project.style.x, range: 0.08...0.92)
                    ValueSlider(title: "По вертикали", value: $model.project.style.y, range: 0.05...0.95)
                    ValueSlider(title: "Обводка", value: $model.project.style.outline, range: 0...8, unit: "px", multiplier: 1)
                }
                Divider()
                VStack(spacing: 13) {
                    Toggle("Подсветка текущего слова", isOn: $model.project.style.karaoke)
                    Toggle("ЗАГЛАВНЫЕ БУКВЫ", isOn: $model.project.style.uppercase)
                }.font(.system(size: 11))
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle").foregroundStyle(Color.nestAccent)
                    Text("Размер указан для кадра 1080 × 1920. Положение задаёт центр строки. Эти настройки применяются ко всем моментам.").lineSpacing(3)
                }.font(.system(size: 10)).foregroundStyle(Color.nestMuted).padding(11).background(Color.nestElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
            }.padding(.bottom, 10)
        }.scrollIndicators(.hidden)
    }
    private func preset(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                (Text("ВАШ ").foregroundColor(.white) + Text("ТЕКСТ").foregroundColor(color)).font(.system(size: 9, weight: .heavy))
                Text(title).font(.system(size: 9)).foregroundStyle(Color.nestMuted)
            }.frame(maxWidth: .infinity).padding(.vertical, 13).background(Color.nestElevated, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
    }
}

struct SmallLabel: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 9, weight: .medium)).tracking(1.1).foregroundStyle(Color.nestMuted) }
}

struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = "%"
    var multiplier: Double = 100
    var body: some View {
        VStack(spacing: 7) {
            HStack {
                Text(title).font(.system(size: 11))
                Spacer()
                Text("\(Int(value * multiplier)) \(unit)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.nestAccent)
            }
            Slider(value: $value, in: range).controlSize(.small)
        }
    }
}

struct CaptionEditor: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(model.clipCaptionIndices.count) строк в моменте").font(.system(size: 10)).foregroundStyle(Color.nestMuted)
                Spacer()
                Button(action: model.addCaption) { Label("Добавить", systemImage: "plus").font(.system(size: 10)) }.buttonStyle(.borderless).disabled(model.selectedClip == nil)
            }
            TextField("Поиск по субтитрам", text: $model.captionSearch).textFieldStyle(.roundedBorder).font(.system(size: 11))
            if model.clipCaptionIndices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "text.bubble").font(.system(size: 27, weight: .light)).foregroundStyle(Color.nestAccent)
                    Text(model.project.captions.isEmpty ? "Сначала распознайте речь" : "Строки не найдены").font(.system(size: 12, weight: .medium))
                    Text("Нажмите «Найти моменты». Текст появится здесь, и каждую строку можно будет изменить.").font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineSpacing(3)
                }.padding(.vertical, 20)
                Spacer()
            } else {
                Text("Время указано в секундах исходного видео").font(.system(size: 9)).foregroundStyle(Color.nestMuted)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(model.clipCaptionIndices, id: \.self) { index in CaptionEditorRow(index: index).id(model.project.captions[index].id) }
                        }
                    }
                    HStack {
                        Button("К текущей строке") { if let c = model.currentCaption { withAnimation { proxy.scrollTo(c.id, anchor: .center) } } }.buttonStyle(.borderless).font(.system(size: 10))
                        Spacer()
                        Text("Автосохранение").font(.system(size: 9)).foregroundStyle(Color.nestMuted)
                    }
                }
            }
        }
    }
}

struct CaptionEditorRow: View {
    @EnvironmentObject var model: AppModel
    let index: Int
    var body: some View {
        if model.project.captions.indices.contains(index) {
            let caption = model.project.captions[index]
            let active = model.currentCaption?.id == caption.id
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Button { model.seekCaption(caption) } label: { Image(systemName: "play.circle").foregroundStyle(Color.nestAccent) }.buttonStyle(.plain).help("Перейти к строке")
                    timeField(start: true, caption: caption)
                    Text("→").foregroundStyle(Color.nestMuted)
                    timeField(start: false, caption: caption)
                    Spacer(minLength: 0)
                    Button { model.deleteCaption(caption.id) } label: { Image(systemName: "xmark").foregroundStyle(Color.nestMuted) }.buttonStyle(.plain).help("Удалить строку")
                }.font(.system(size: 9, design: .monospaced))
                TextField("Текст субтитра", text: $model.project.captions[index].text, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .medium)).lineLimit(1...5)
            }.padding(11).background(active ? Color.nestAccent.opacity(0.12) : Color.nestElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(active ? Color.nestAccent.opacity(0.5) : Color.clear, lineWidth: 1))
        }
    }
    private func timeField(start: Bool, caption: Caption) -> some View {
        TextField("сек", value: Binding(get: { start ? caption.start : caption.end }, set: { value in
            guard value.isFinite, model.project.captions.indices.contains(index) else { return }
            if start { model.project.captions[index].start = min(max(0, value), caption.end - 0.05) }
            else { model.project.captions[index].end = min(model.project.duration, max(caption.start + 0.05, value)) }
            model.project.captions[index].words = []
        }), format: .number.precision(.fractionLength(2))).textFieldStyle(.roundedBorder).frame(width: 63)
    }
}

struct FramingEditor: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SmallLabel(text: "КОМПОЗИЦИЯ 9:16")
                ForEach(VideoLayout.allCases) { layout in
                    Button { model.project.framing.layout = layout } label: {
                        HStack(spacing: 12) {
                            LayoutIcon(layout: layout).frame(width: 30, height: 45)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(layout.rawValue).font(.system(size: 12, weight: .medium))
                                Text(layout.explanation).font(.system(size: 9)).foregroundStyle(Color.nestMuted).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: model.project.framing.layout == layout ? "checkmark.circle.fill" : "circle").foregroundStyle(model.project.framing.layout == layout ? Color.nestAccent : Color.nestMuted.opacity(0.4))
                        }.padding(11).background(model.project.framing.layout == layout ? Color.nestAccent.opacity(0.1) : Color.nestElevated.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain)
                }
                if model.project.framing.layout == .fill || model.project.framing.layout == .streamer {
                    ValueSlider(title: "Смещение основного кадра", value: $model.project.framing.horizontal, range: 0...1)
                }
                if model.project.framing.layout == .streamer {
                    Divider()
                    SmallLabel(text: "ОБЛАСТЬ КАМЕРЫ В ИСХОДНИКЕ")
                    Text("Координаты считаются от левого верхнего угла. X/Y — положение, ширина и высота — размер области.").font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineSpacing(3)
                    HStack {
                        Button("Слева снизу") { model.project.framing.cameraX = 0; model.project.framing.cameraY = 0.65; model.project.framing.cameraWidth = 0.24; model.project.framing.cameraHeight = 0.34 }
                        Button("Справа снизу") { model.project.framing.cameraX = 0.75; model.project.framing.cameraY = 0.65; model.project.framing.cameraWidth = 0.24; model.project.framing.cameraHeight = 0.34 }
                    }.font(.system(size: 9)).buttonStyle(.bordered)
                    ValueSlider(title: "X камеры", value: $model.project.framing.cameraX, range: 0...0.95)
                    ValueSlider(title: "Y камеры", value: $model.project.framing.cameraY, range: 0...0.95)
                    ValueSlider(title: "Ширина области", value: $model.project.framing.cameraWidth, range: 0.05...1)
                    ValueSlider(title: "Высота области", value: $model.project.framing.cameraHeight, range: 0.05...1)
                }
                Button(action: model.refreshPreview) { Label("Обновить предпросмотр", systemImage: "arrow.clockwise").font(.system(size: 11)).frame(maxWidth: .infinity).padding(.vertical, 4) }.buttonStyle(.borderedProminent).disabled(model.selectedClip == nil)
                Text("После изменения композиции обновите предпросмотр. Экспорт всегда использует актуальные настройки.").font(.system(size: 10)).foregroundStyle(Color.nestMuted).lineSpacing(3)
            }.padding(.bottom, 10)
        }.scrollIndicators(.hidden)
    }
}

struct LayoutIcon: View {
    let layout: VideoLayout
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.nestAccent.opacity(layout == .reference ? 0.3 : 0.06))
                if layout == .streamer {
                    VStack(spacing: 2) { RoundedRectangle(cornerRadius: 2).fill(Color.nestAccent.opacity(0.6)); RoundedRectangle(cornerRadius: 2).fill(Color.nestAccent).frame(height: geo.size.height * 0.32) }.padding(3)
                } else {
                    RoundedRectangle(cornerRadius: 2).fill(Color.nestAccent.opacity(0.7)).frame(height: layout == .fill ? geo.size.height - 6 : geo.size.height * 0.34).padding(.horizontal, 3)
                }
            }.overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.nestAccent.opacity(0.45), lineWidth: 1))
        }
    }
}
