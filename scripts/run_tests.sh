#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$ROOT_DIR/src"
TINYASR_DIR="${TINYASR_DIR:-$(cd "$ROOT_DIR/.." && pwd)/tinyasr}"
LIB_PATH="$TINYASR_DIR/target/release/libtinyasr.a"
INCLUDE_DIR="$TINYASR_DIR/include"
TEST_BIN="/tmp/sotto-unit-tests"
TEST_SRC="/tmp/sotto-unit-tests.swift"

cat <<EOF > "$TEST_SRC"
import Foundation

@main
struct TestRunner {
    static func main() {
        var passed = 0
        func check(_ cond: Bool, _ msg: String) {
            if !cond {
                fputs("FAIL: \\(msg)\\n", stderr)
                exit(1)
            }
            passed += 1
        }

        // 1. formatWords
        let words = [
            ASRWord(text: "Hello,", start: 0.0, end: 0.4, join: false),
            ASRWord(text: "world.", start: 0.4, end: 0.8, join: false),
            ASRWord(text: "\\n\\n", start: 0.8, end: 0.9, join: true),
            ASRWord(text: "Next", start: 0.9, end: 1.2, join: false),
            ASRWord(text: "line.", start: 1.2, end: 1.5, join: false),
        ]
        check(TinyASREngine.formatWords(words) == "Hello, world.\\n\\nNext line.", "formatWords joins paragraphs and spaces properly")

        // 2. HistoryStore persistence, search, update, delete, clear
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("sotto-test-\\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let store1 = HistoryStore(storageURL: tmpURL)
        let rec = TranscriptRecord(
            id: UUID(),
            title: "voice-note.m4a",
            source: .file,
            language: "en",
            modelPackID: "en-ru-uk",
            createdAt: Date(),
            durationSeconds: 12.5,
            text: "Buy milk and eggs tomorrow morning.",
            filePath: nil,
            words: []
        )
        store1.add(rec)
        check(store1.records.count == 1, "HistoryStore add")
        check(store1.filtered(query: "milk").count == 1, "HistoryStore search match")
        check(store1.filtered(query: "banana").isEmpty, "HistoryStore search non-match")
        check(rec.wordCount == 6, "TranscriptRecord wordCount")
        check(rec.formattedDuration == "0:13", "TranscriptRecord formattedDuration")

        let store2 = HistoryStore(storageURL: tmpURL)
        check(store2.records.count == 1 && store2.records[0].title == "voice-note.m4a", "HistoryStore reload from disk")

        store2.updateText(id: rec.id, text: "Updated note text.")
        check(store2.records[0].text == "Updated note text.", "HistoryStore updateText")

        store2.delete(id: rec.id)
        check(store2.records.isEmpty, "HistoryStore delete")

        store2.add(rec)
        store2.clearAll()
        check(store2.records.isEmpty, "HistoryStore clearAll")

        // 3. Cancellation support
        let engine = TinyASREngine()
        let root = "$TINYASR_DIR"
        try! engine.loadModel(
            asrPath: "\\(root)/models-unpacked/en-ru-uk.tzf",
            vadPath: "\\(root)/models-unpacked/silero_vad.onnx",
            paraPath: "\\(root)/models-unpacked/tinypar.tpar"
        )
        var didCancel = false
        do {
            _ = try engine.transcribeFile(
                pcm: [Float](repeating: 0, count: 16000),
                language: "en",
                beam: 0,
                shouldCancel: { true }
            )
        } catch TinyASRError.cancelled {
            didCancel = true
        } catch {
            fputs("FAIL: Unexpected error \\(error)\\n", stderr)
            exit(1)
        }
        check(didCancel, "transcribeFile respects shouldCancel")

        // 4. Deterministic replace rules & filler stripping
        let rules = [
            ReplaceRule(find: "herder", replace: "Herdr", caseSensitive: false, wholeWord: true, enabled: true),
            ReplaceRule(find: "based", replace: "paste", caseSensitive: false, wholeWord: true, enabled: true),
            ReplaceRule(find: "disabled", replace: "NOPE", caseSensitive: false, wholeWord: true, enabled: false),
        ]
        let cleaned = TextPostProcessor.applyDeterministic(
            "um, I want to use herder and uh based it disabled here",
            rules: rules,
            stripFillers: true
        )
        check(cleaned == "I want to use Herdr and paste it disabled here", "TextPostProcessor deterministic cleanup failed: got '\\(cleaned)'")

        print("ALL \\(passed) UNIT TESTS PASSED")
    }
}
EOF

swiftc \
  -O \
  -parse-as-library \
  -swift-version 5 \
  -I "$INCLUDE_DIR" \
  -Xcc "-I$INCLUDE_DIR" \
  -import-objc-header "$SRC_DIR/BridgingHeader.h" \
  "$SRC_DIR/TinyASREngine.swift" \
  "$SRC_DIR/TextPostProcessor.swift" \
  "$SRC_DIR/HistoryStore.swift" \
  "$TEST_SRC" \
  "$LIB_PATH" \
  -framework Foundation \
  -framework Accelerate \
  -o "$TEST_BIN"

"$TEST_BIN"
rm -f "$TEST_BIN" "$TEST_SRC"

# 4. End-to-end CLI smoke test with auto language detection
TMP_WAV="/tmp/sotto_e2e_test.aiff"
say -o "$TMP_WAV" "Sotto test complete. On device speech recognition powered by tiny A S R."
"$ROOT_DIR/build/sotto-cli" "$TMP_WAV" auto
rm -f "$TMP_WAV"
