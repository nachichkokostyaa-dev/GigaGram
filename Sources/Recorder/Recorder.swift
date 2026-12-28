import SwiftUI
import AppKit
import AVFoundation
import Combine

private let fm = FileManager.default
private let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/GigaDictaphone")
private let sessions = root.appendingPathComponent("Recordings")
private func resource(_ name: String) -> URL {
    Bundle.main.resourceURL!.appendingPathComponent(name)
}
private func makeFolders() throws {
    try fm.createDirectory(at: sessions, withIntermediateDirectories: true)
}

struct Recording: Codable, Identifiable {
    var id = UUID()
    var title: String
    var date = Date()
    var duration: Double = 0
    var transcript = ""
    var wav: URL { sessions.appendingPathComponent(id.uuidString + ".wav") }
    var marker: URL { sessions.appendingPathComponent(id.uuidString + ".done") }
    var metadata: URL { sessions.appendingPathComponent(id.uuidString + ".json") }
}
private func timestamp(_ seconds: Double) -> String {
    let n = max(0, Int(seconds))
    return String(format: "%02d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
}
private func wavHeader(_ size: UInt32) -> Data {
    var data = Data()
    func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
    func u32(_ value: UInt32) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
    func u16(_ value: UInt16) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
    ascii("RIFF"); u32(36 + size); ascii("WAVE"); ascii("fmt "); u32(16)
    u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
    ascii("data"); u32(size)
    return data
}

final class MicCapture {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var file: FileHandle?
    private var bytes: UInt32 = 0
    private var active = false
    private var tapped = false
    private var errorSent = false
    private var converter: AVAudioConverter?
    func start(url: URL, level: @escaping (Float, Double) -> Void,
               failure: @escaping (String) -> Void) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        file = handle
        bytes = 0
        active = true
        errorSent = false
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
                                         channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: format, to: target) else {
            _ = stop()
            throw NSError(domain: "GigaDictaphone", code: 1, userInfo: [NSLocalizedDescriptionKey: "Микрофон недоступен."])
        }
        converter = conv
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            guard self.active, let file = self.file else { return }
            let frames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / format.sampleRate)) + 128
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: frames) else { return }
            var consumed = false
            var err: NSError?
            let result = conv.convert(to: out, error: &err) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            if result == .error {
                if !self.errorSent { self.errorSent = true; failure(err?.localizedDescription ?? "Ошибка преобразования звука") }
                return
            }
            let count = Int(out.frameLength)
            guard count > 0, let samples = out.int16ChannelData?[0] else { return }
            let size = count * 2
            guard UInt64(self.bytes) + UInt64(size) <= UInt64(UInt32.max - 36) else {
                if !self.errorSent { self.errorSent = true; failure("Достигнут предел размера WAV.") }
                return
            }
            do {
                try file.write(contentsOf: Data(bytes: samples, count: size))
                self.bytes += UInt32(size)
                var power: Float = 0
                for index in 0..<count {
                    let sample = Float(samples[index]) / 32768
                    power += sample * sample
                }
                level(sqrt(power / Float(count)), Double(self.bytes) / 32000)
            } catch {
                if !self.errorSent { self.errorSent = true; failure(error.localizedDescription) }
            }
        }
        tapped = true
        engine.prepare()
        do { try engine.start() } catch { _ = stop(); throw error }
    }
    @discardableResult func stop() -> Double {
        engine.stop()
        if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }
        lock.lock()
        defer { lock.unlock() }
        active = false
        if let file {
            do {
                try file.seek(toOffset: 0)
                try file.write(contentsOf: wavHeader(bytes))
                try file.synchronize()
                try file.close()
            } catch { NSLog("WAV close: %@", error.localizedDescription) }
        }
        file = nil
        converter = nil
        return Double(bytes) / 32000
    }
}

struct WorkerMessage: Decodable {
    let event: String
    var text: String?
    var seconds: Double?
    var message: String?
    var engine: String?
}

enum Phase: Equatable {
    case idle, loading, recording, finishing
    var busy: Bool { self != .idle }
}

@MainActor final class RecorderModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var records: [Recording] = []
    @Published var selected: UUID?
    @Published var query = ""
    @Published var phase: Phase = .idle
    @Published var level: Float = 0
    @Published var elapsed: Double = 0
    @Published var processed: Double = 0
    @Published var status = "Готов к записи"
    @Published var errorMessage: String?
    @Published var isPlaying = false
    @Published var activeID: UUID?
    private var process: Process?
    private var mic: MicCapture?
    private var player: AVAudioPlayer?
    private var workerFailure = false
    private var requestID = UUID()
    private var logHandle: FileHandle?

    override init() {
        super.init()
        do {
            try makeFolders()
            let urls = try fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)
            records = urls.filter { $0.pathExtension == "json" }.compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(Recording.self, from: data)
            }.sorted { $0.date > $1.date }
            // Restore valid WAV lengths after an unexpected interruption.
            for i in records.indices {
                let url = records[i].wav
                if let size = (try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber,
                   size.uint64Value >= 44, size.uint64Value <= UInt64(UInt32.max) {
                    let bytes = UInt32(size.uint64Value - 44)
                    if abs(records[i].duration - Double(bytes)/32000) > 0.001,
                       let file = try? FileHandle(forWritingTo: url) {
                        try? file.seek(toOffset: 0)
                        try? file.write(contentsOf: wavHeader(bytes))
                        try? file.close()
                        records[i].duration = Double(bytes)/32000
                        persist(records[i].id)
                    }
                }
            }
            selected = records.first?.id
        } catch { errorMessage = error.localizedDescription }
    }
    var current: Recording? { records.first { $0.id == selected } }
    var filtered: [Recording] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? records : records.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.transcript.localizedCaseInsensitiveContains(q)
        }
    }
    var python: URL { root.appendingPathComponent("venv/bin/python") }
    var installed: Bool {
        fm.isExecutableFile(atPath: python.path) &&
        fm.fileExists(atPath: root.appendingPathComponent("model-ready.txt").path)
    }
    private func persist(_ id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        do { try JSONEncoder().encode(record).write(to: record.metadata, options: .atomic) }
        catch { errorMessage = "Не удалось сохранить запись: " + error.localizedDescription }
    }
    private func index(_ id: UUID?) -> Int? { records.firstIndex { $0.id == id } }
    func editTitle(_ value: String) {
        guard let i = index(selected), let id = selected else { return }
        records[i].title = value
        persist(id)
    }
    func editTranscript(_ value: String) {
        guard let i = index(selected), let id = selected, activeID != id else { return }
        records[i].transcript = value
        persist(id)
    }
    func setup() {
        let url = resource("Setup.command")
        guard fm.fileExists(atPath: url.path) else {
            errorMessage = "Скрипт настройки не найден. Запустите приложение из .app."
            return
        }
        NSWorkspace.shared.open(url)
        status = "После настройки в Терминале нажмите «Запись»"
    }
    func start() {
        guard !phase.busy else { return }
        guard installed else { setup(); return }
        stopPlaying()
        requestID = UUID()
        let token = requestID
        phase = .loading
        status = "Доступ к микрофону…"
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard phase == .loading, requestID == token else { return }
            guard allowed else {
                phase = .idle
                status = "Нет доступа к микрофону"
                errorMessage = "Разрешите микрофон в «Системные настройки → Конфиденциальность и безопасность → Микрофон»."
                return
            }
            beginWorker()
        }
    }
    private func beginWorker() {
        var record = Recording(title: "Новая запись")
        record.title = record.date.formatted(date: .abbreviated, time: .shortened)
        do {
            try wavHeader(0).write(to: record.wav)
            records.insert(record, at: 0)
            activeID = record.id
            selected = record.id
            persist(record.id)
            workerFailure = false
            elapsed = 0; processed = 0; level = 0
            status = "Загрузка модели GigaAM v4…"
            let pipe = Pipe()
            let log = root.appendingPathComponent("worker.log")
            try Data().write(to: log)
            logHandle = try FileHandle(forWritingTo: log)
            let task = Process()
            task.executableURL = python
            task.arguments = ["-u", resource("worker.py").path, "--wav", record.wav.path, "--done", record.marker.path]
            var env = ProcessInfo.processInfo.environment
            env["PYTHONUNBUFFERED"] = "1"
            env["OMP_NUM_THREADS"] = "4"
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            task.environment = env
            task.standardOutput = pipe
            task.standardError = logHandle
            try task.run()
            process = task
            let reader = pipe.fileHandleForReading
            let id = record.id
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var pending = Data()
                while true {
                    let bytes = reader.availableData
                    if bytes.isEmpty { break }
                    pending.append(bytes)
                    while let newline = pending.firstIndex(of: 10) {
                        let line = Data(pending[..<newline])
                        pending.removeSubrange(...newline)
                        if let event = try? JSONDecoder().decode(WorkerMessage.self, from: line) {
                            DispatchQueue.main.async { self?.receive(event, id: id) }
                        }
                    }
                }
                task.waitUntilExit()
                let code = task.terminationStatus
                DispatchQueue.main.async { self?.ended(code: code, id: id) }
            }
        } catch {
            phase = .idle; activeID = nil
            errorMessage = error.localizedDescription
            status = "Не удалось запустить модель"
            try? logHandle?.close()
            logHandle = nil
        }
    }
    private func receive(_ msg: WorkerMessage, id: UUID) {
        guard activeID == id, let i = index(id) else { return }
        switch msg.event {
        case "ready":
            guard phase == .loading else { return }
            let capture = MicCapture()
            do {
                try capture.start(url: records[i].wav, level: { [weak self] l, d in
                    DispatchQueue.main.async {
                        guard let self, self.phase == .recording else { return }
                        self.level = l
                        self.elapsed = d
                    }
                }, failure: { [weak self] message in
                    DispatchQueue.main.async {
                        self?.errorMessage = message
                        self?.stop()
                    }
                })
                mic = capture
                phase = .recording
                status = "Запись · GigaAM v4 · " + (msg.engine ?? "CPU")
            } catch {
                errorMessage = error.localizedDescription
                stop()
            }
        case "partial", "final":
            records[i].transcript = msg.text ?? records[i].transcript
            processed = msg.seconds ?? processed
            persist(id)
            if msg.event == "final" { status = "Расшифровка завершена" }
        case "error":
            workerFailure = true
            errorMessage = msg.message ?? "Ошибка распознавания"
            status = "Ошибка распознавания; звук сохранён"
            if phase == .recording { stop() }
        case "status":
            status = msg.message ?? status
        default: break
        }
    }
    func stop() {
        guard let id = activeID, let i = index(id) else {
            if phase == .loading { phase = .idle; status = "Запись отменена" }
            return
        }
        if phase == .loading {
            phase = .finishing
            status = "Отмена загрузки…"
            process?.terminate()
            return
        }
        guard phase == .recording else { return }
        phase = .finishing
        level = 0
        if let mic {
            elapsed = mic.stop()
            self.mic = nil
        }
        records[i].duration = elapsed
        persist(id)
        do { try Data().write(to: records[i].marker, options: .atomic) }
        catch {
            errorMessage = error.localizedDescription
            process?.terminate()
        }
        status = "Завершение расшифровки…"
    }
    private func ended(code: Int32, id: UUID) {
        guard activeID == id else { return }
        let wasRecording = phase == .recording
        if let mic {
            elapsed = mic.stop()
            self.mic = nil
        }
        if let i = index(id) {
            records[i].duration = elapsed
            persist(id)
            try? fm.removeItem(at: records[i].marker)
        }
        if code != 0 && (wasRecording || workerFailure || phase == .loading) {
            status = "Модель остановлена с ошибкой. Аудио сохранено."
            if errorMessage == nil { errorMessage = "Проверьте журнал worker.log в папке приложения." }
        } else {
            status = "Готов к записи"
        }
        phase = .idle
        level = 0
        activeID = nil
        process = nil
        try? logHandle?.close()
        logHandle = nil
    }
    func copy() {
        guard let current else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(current.transcript, forType: .string)
    }
    func export(audio: Bool) {
        guard let current, activeID != current.id else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (current.title.isEmpty ? "Запись" : current.title)
            .replacingOccurrences(of: "/", with: "-") + (audio ? ".wav" : ".txt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if audio { try Data(contentsOf: current.wav).write(to: url, options: .atomic) }
            else { try current.transcript.write(to: url, atomically: true, encoding: .utf8) }
        } catch { errorMessage = error.localizedDescription }
    }
    func togglePlayback() {
        if isPlaying { stopPlaying(); return }
        guard let current, activeID != current.id else { return }
        do {
            let p = try AVAudioPlayer(contentsOf: current.wav)
            p.delegate = self
            player = p
            isPlaying = p.play()
        } catch { errorMessage = error.localizedDescription }
    }
    func stopPlaying() {
        player?.stop()
        player = nil
        isPlaying = false
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.player === player { self.stopPlaying() }
        }
    }
    func revealFolder() { NSWorkspace.shared.open(sessions) }
    func remove() {
        guard let current, current.id != activeID else { return }
        let alert = NSAlert()
        alert.messageText = "Удалить запись?"
        alert.informativeText = "Аудио и текст будут удалены с этого Mac."
        alert.addButton(withTitle: "Отмена")
        alert.addButton(withTitle: "Удалить")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        stopPlaying()
        do {
            if fm.fileExists(atPath: current.wav.path) { try fm.removeItem(at: current.wav) }
            if fm.fileExists(atPath: current.metadata.path) { try fm.removeItem(at: current.metadata) }
            records.removeAll { $0.id == current.id }
            selected = records.first?.id
        } catch { errorMessage = error.localizedDescription }
    }
}
