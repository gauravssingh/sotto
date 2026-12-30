import Foundation

@main
struct TinyASRCLI {
    static func main() {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            fputs("Usage: sotto-cli <audio-file> [lang] [model-tzf-path]\n", stderr)
            exit(2)
        }
        let audioPath = args[1]
        let requestedLang = args.count >= 3 ? args[2] : "auto"
        let root = "/Users/gauravsingh/projects/tinyasr"
        let asrPath = args.count >= 4 ? args[3] : "\(root)/models-unpacked/en-ru-uk.tzf"
        let vadPath = "\(root)/models-unpacked/silero_vad.onnx"
        let paraPath = "\(root)/models-unpacked/tinypar.tpar"
        let lidPath = "\(root)/models-unpacked/tinylid.bin"

        let engine = TinyASREngine()
        do {
            let t0 = CFAbsoluteTimeGetCurrent()
            try engine.loadModel(asrPath: asrPath, vadPath: vadPath, paraPath: paraPath)
            let url = URL(fileURLWithPath: audioPath)
            let pcm = try AudioCapture.loadPCM16k(from: url)
            let audioSec = Double(pcm.count) / 16000.0

            var lang = requestedLang
            var lidNote = ""
            if requestedLang == "auto" {
                engine.loadLID(lidPath: lidPath, vadPath: vadPath)
                if let detected = engine.detectLanguage(pcm: pcm, candidates: engine.supportedLanguages) {
                    lang = detected.code
                    lidNote = String(format: " (auto %.0f%%)", detected.probability * 100)
                } else {
                    lang = engine.supportedLanguages.first ?? "en"
                }
            }
            let loadSec = CFAbsoluteTimeGetCurrent() - t0

            let t1 = CFAbsoluteTimeGetCurrent()
            let words = try engine.transcribeFile(pcm: pcm, language: lang, beam: 0)
            let inferSec = max(0.001, CFAbsoluteTimeGetCurrent() - t1)

            print(TinyASREngine.formatWords(words))
            fputs(
                String(
                    format: "[sotto-cli] lang=%@%@ audio=%.2fs load+lid=%.2fs infer=%.2fs speed=%.1fx realtime\n",
                    lang, lidNote, audioSec, loadSec, inferSec, audioSec / inferSec
                ),
                stderr
            )
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
