import SwiftUI
import AppKit

@main
struct GigaDictaphoneApp: App {
    @StateObject private var model = RecorderModel()
    var body: some Scene {
        Window("Giga Диктофон", id: "recorder") {
            MainView(model: model)
                .frame(minWidth: 850, minHeight: 560)
        }
        .defaultSize(width: 1050, height: 690)
        .commands {
            CommandGroup(after: .newItem) {
                Button(model.phase.busy ? "Остановить запись" : "Начать запись") {
                    model.phase.busy ? model.stop() : model.start()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.phase == .finishing)
            }
        }
        MenuBarExtra("Giga Диктофон", systemImage: model.phase == .recording ? "waveform.circle.fill" : "waveform.circle") {
            Text(model.status)
            if model.phase == .recording {
                Button("Остановить запись") { model.stop() }
            } else if model.phase == .loading {
                Button("Отменить загрузку") { model.stop() }
            } else {
                Button("Начать запись") { model.start() }.disabled(model.phase.busy)
            }
            Button("Показать файлы") { model.revealFolder() }
            Divider()
            Button("Завершить приложение") {
                if model.phase.busy { model.stop() } else { NSApp.terminate(nil) }
            }
        }
    }
}

struct MainView: View {
    @ObservedObject var model: RecorderModel
    @State private var meterHistory = Array(repeating: Float(0), count: 40)
    private var selectedActive: Bool { model.activeID != nil && model.activeID == model.selected }
    var body: some View {
        HSplitView {
            sidebar.frame(minWidth: 225, idealWidth: 265, maxWidth: 320)
            VStack(spacing: 0) {
                header
                Divider()
                if let record = model.current {
                    editor(record)
                } else {
                    VStack(spacing: 13) {
                        Image(systemName: "waveform")
                            .font(.system(size: 54, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Начните новую запись").font(.title2.weight(.semibold))
                        Text("Расшифровка появится здесь во время разговора.")
                            .foregroundStyle(.secondary)
                        Button { model.start() } label: {
                            Label("Новая запись", systemImage: "mic.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(model.phase.busy)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                recordingBar
            }
            .frame(minWidth: 500)
        }
        .onChange(of: model.level) { newValue in
            meterHistory.removeFirst()
            meterHistory.append(min(1, sqrt(max(0, newValue)) * 1.8))
        }
        .onChange(of: model.selected) { _ in
            model.stopPlaying()
        }
        .onChange(of: model.phase) { newPhase in
            if newPhase == .idle {
                meterHistory = Array(repeating: Float(0), count: 40)
            }
        }
        .alert("Giga Диктофон", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 33))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Giga Диктофон").font(.headline)
                    Text("Локальная расшифровка").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top, 5)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск записей", text: $model.query).textFieldStyle(.plain)
            }
            .padding(9)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            Button { model.start() } label: {
                Label("Новая запись", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(model.phase.busy)
            Text("ЗАПИСИ").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 4)
            if model.filtered.isEmpty {
                Text(model.query.isEmpty ? "Пока нет записей" : "Ничего не найдено")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(7)
                Spacer()
            } else {
                List(selection: $model.selected) {
                    ForEach(model.filtered) { record in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(record.title.isEmpty ? "Без названия" : record.title)
                                    .font(.callout.weight(.medium)).lineLimit(1)
                                Spacer()
                                if model.activeID == record.id {
                                    Circle().fill(.red).frame(width: 7, height: 7)
                                }
                            }
                            Text(record.transcript.isEmpty ? "Аудиозапись" : record.transcript)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(record.date.formatted(date: .numeric, time: .shortened) + "   " +
                                 timestamp(record.duration))
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 5)
                        .tag(record.id)
                    }
                }
                .listStyle(.sidebar)
            }
            Divider()
            Button { model.setup() } label: {
                Label("Настроить модель", systemImage: "gearshape")
            }
            .buttonStyle(.plain).disabled(model.phase.busy)
            Button { model.revealFolder() } label: {
                Label("Папка записей", systemImage: "folder")
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(.regularMaterial)
    }
    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let record = model.current {
                    TextField("Название записи", text: Binding(
                        get: { model.current?.title ?? "" },
                        set: { model.editTitle($0) }
                    ))
                    .font(.title2.weight(.semibold)).textFieldStyle(.plain)
                    Text(record.date.formatted(date: .long, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Расшифровка").font(.title2.weight(.semibold))
                }
            }
            Spacer()
            if model.current != nil {
                Button { model.copy() } label: { Image(systemName: "doc.on.doc") }
                    .help("Копировать текст")
                Menu {
                    Button("Сохранить текст (.txt)") { model.export(audio: false) }
                    Button("Сохранить аудио (.wav)") { model.export(audio: true) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderlessButton)
                .disabled(selectedActive)
                Button(role: .destructive) { model.remove() } label: {
                    Image(systemName: "trash")
                }
                .disabled(selectedActive)
                .help("Удалить запись")
            }
        }.padding(20)
    }
    private func editor(_ record: Recording) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Текст записи").font(.headline)
                Spacer()
                Text(record.transcript.split(whereSeparator: { $0.isWhitespace }).count.formatted() + " слов")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if selectedActive {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(record.transcript.isEmpty ? "Ожидаю речь…" : record.transcript)
                            .font(.system(size: 17)).lineSpacing(6)
                            .foregroundStyle(record.transcript.isEmpty ? Color.secondary : Color.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .onChange(of: record.transcript) { _ in proxy.scrollTo("end", anchor: .bottom) }
                }
            } else {
                TextEditor(text: Binding(
                    get: { model.current?.transcript ?? "" },
                    set: { model.editTranscript($0) }
                ))
                .font(.system(size: 17))
                .scrollContentBackground(.hidden)
            }
            HStack {
                Button { model.togglePlayback() } label: {
                    Label(model.isPlaying ? "Остановить" : "Прослушать", systemImage: model.isPlaying ? "stop.fill" : "play.fill")
                }
                .disabled(selectedActive || record.duration <= 0)
                Text(timestamp(record.duration)).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
            }
        }.padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var recordingBar: some View {
        VStack(spacing: 9) {
            HStack(spacing: 15) {
                Button {
                    if model.phase.busy { model.stop() } else { model.start() }
                } label: {
                    ZStack {
                        Circle().fill(model.phase == .recording ? Color.red : Color.accentColor)
                        Image(systemName: model.phase == .idle ? "mic.fill" : "stop.fill")
                            .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                    }.frame(width: 50, height: 50)
                }
                .buttonStyle(.plain)
                .disabled(model.phase == .finishing)
                .help(model.phase == .idle ? "Начать запись" : "Остановить запись")
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        if model.phase == .recording { Circle().fill(.red).frame(width: 7, height: 7) }
                        Text(timestamp(model.elapsed)).font(.title2.monospacedDigit().weight(.medium))
                    }
                    Text(model.status).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach(meterHistory.indices, id: \.self) { i in
                        Capsule().fill(model.phase == .recording ? Color.red.opacity(0.75) : Color.secondary.opacity(0.22))
                            .frame(width: 3, height: max(4, CGFloat(meterHistory[i]) * 42))
                    }
                }.frame(height: 44)
                if model.phase == .loading || model.phase == .finishing {
                    ProgressView().controlSize(.small)
                }
            }
            if model.phase == .recording || model.phase == .finishing {
                HStack {
                    Text("Распознано " + timestamp(model.processed))
                    Spacer()
                    Text("Отставание: " + String(format: "%.1f с", max(0, model.elapsed - model.processed)))
                }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                ProgressView(value: min(model.processed, max(0.1, model.elapsed)), total: max(0.1, model.elapsed))
                    .progressViewStyle(.linear)
            }
        }.padding(18)
    }
}
