import AVFoundation
import Speech

/// Speech to text on this Mac. Refuses to run if macOS would send the audio away.
public final class Listener {
    private let engine = AVAudioEngine(); private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?
    public private(set) var isListening = false
    public init() {}
    public func start(level: @escaping (Float) -> Void, text: @escaping (String, Bool) -> Void, failed: @escaping (String) -> Void) {
        func on(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }
        SFSpeechRecognizer.requestAuthorization { s in AVCaptureDevice.requestAccess(for: .audio) { mic in on {
            guard s == .authorized, mic else { return failed("Voice needs Microphone and Speech Recognition access.") }
            guard let r = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")), r.isAvailable, r.supportsOnDeviceRecognition else { return failed("On-device speech is not available for your language. Type it instead.") }
            let q = SFSpeechAudioBufferRecognitionRequest(); q.requiresOnDeviceRecognition = true; q.shouldReportPartialResults = true; self.request = q
            let node = self.engine.inputNode
            node.installTap(onBus: 0, bufferSize: 1024, format: node.outputFormat(forBus: 0)) { b, _ in q.append(b)
                if let d = b.floatChannelData?[0] { var x: Float = 0; for i in 0..<Int(b.frameLength) { x += d[i] * d[i] }; let v = (x / Float(max(1, b.frameLength))).squareRoot(); on { level(min(1, v * 12)) } } }
            do { try self.engine.start() } catch { node.removeTap(onBus: 0); return failed("The microphone could not be started.") }
            self.isListening = true
            self.task = r.recognitionTask(with: q) { res, err in on { if let res { text(res.bestTranscription.formattedString, res.isFinal) }; if err != nil || res?.isFinal == true { self.stop() } } } } } } }
    public func stop() { guard isListening else { return }; isListening = false; engine.stop(); engine.inputNode.removeTap(onBus: 0); request?.endAudio(); request = nil; task = nil }
}
