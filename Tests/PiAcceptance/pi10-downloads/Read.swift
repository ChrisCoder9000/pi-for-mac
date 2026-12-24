import Foundation
import Vision
for path in CommandLine.arguments.dropFirst() {
    let recognizer = VNRecognizeTextRequest()
    recognizer.recognitionLevel = .accurate
    recognizer.recognitionLanguages = ["en-US"]
    try VNImageRequestHandler(url: URL(fileURLWithPath: path)).perform([recognizer])
    let text = (recognizer.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").lowercased()
    print(path, text)
    let match = text.contains("stay on this mac") && text.contains("incognito")
    guard match == (path == "private.png") else { exit(1) }
}
print("PASS Private downloads explain the persistent files. Ordinary downloads omit this warning.")
