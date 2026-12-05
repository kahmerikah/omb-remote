import AVFoundation
import Speech
import SwiftUI
import Vision
import VisionKit

/// Voice notes, transcribed on the iPhone (never sent to a server) when the device supports it.
@MainActor
final class Dictation: ObservableObject {
    @Published var text = ""
    @Published private(set) var listening = false
    @Published var problem: String?
    /// Something was dictated in this session (the capture is marked as a voice note).
    @Published private(set) var used = false

    private let recognizer = SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func toggle() {
        if listening { stop() } else { Task { await start() } }
    }

    func start() async {
        problem = nil
        let auth = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard auth == .authorized else { problem = "Allow speech recognition in iOS Settings to dictate."; return }
        guard await AVAudioApplication.requestRecordPermission() else { problem = "Allow the microphone in iOS Settings to dictate."; return }
        guard let recognizer, recognizer.isAvailable else { problem = "Dictation isn't available right now."; return }
        guard recognizer.supportsOnDeviceRecognition else {
            problem = "This iPhone can't transcribe on device, so $ØMB won't send your voice anywhere. Type instead."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.requiresOnDeviceRecognition = true
            request = req
            let input = engine.inputNode
            Self.tap(input, into: req)
            engine.prepare()
            try engine.start()
            listening = true
            used = true
            let start = text.isEmpty ? "" : text + " "
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result { self.text = start + result.bestTranscription.formattedString }
                    if error != nil || (result?.isFinal ?? false) { self.stop() }
                }
            }
        } catch {
            problem = "Couldn't start the microphone."
            stop()
        }
    }

    /// Built outside the main actor: the audio engine calls this block on its own thread.
    nonisolated private static func tap(_ input: AVAudioInputNode, into req: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
    }

    func stop() {
        guard listening || task != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil; request = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Reads text from photos and scans on the iPhone.
enum OCR {
    static func text(in images: [UIImage]) async -> String {
        var out: [String] = []
        for img in images {
            guard let cg = img.cgImage else { continue }
            let lines: [String] = await withCheckedContinuation { c in
                let req = VNRecognizeTextRequest { r, _ in
                    let obs = (r.results as? [VNRecognizedTextObservation]) ?? []
                    c.resume(returning: obs.compactMap { $0.topCandidates(1).first?.string })
                }
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = true
                do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { c.resume(returning: []) }
            }
            out.append(lines.joined(separator: "\n"))
        }
        return out.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The system document scanner (edge detection, perspective correction).
struct DocumentScanner: UIViewControllerRepresentable {
    var onDone: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onDone: ([UIImage]) -> Void
        init(onDone: @escaping ([UIImage]) -> Void) { self.onDone = onDone }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onDone((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { onDone([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { onDone([]) }
    }
}
