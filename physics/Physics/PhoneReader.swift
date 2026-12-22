import Foundation
import Vision

/// Apple's text reader on the phone: works offline and without Gemini, but it is weak at formulas and can't see figures.
enum PhoneReader {
    static func text(_ jpeg: Data) async -> String {
        await Task.detached(priority: .userInitiated) {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            let known = (try? r.supportedRecognitionLanguages()) ?? []
            r.recognitionLanguages = ["tr-TR", "en-US"].filter { known.contains($0) }
            r.usesLanguageCorrection = true
            guard (try? VNImageRequestHandler(data: jpeg).perform([r])) != nil else { return "" }
            return joinLines((r.results ?? []).compactMap { $0.topCandidates(1).first?.string })
        }.value
    }

    /// Puts words and sentences that were broken by the narrow column back together. Options keep their own line.
    static func joinLines(_ lines: [String]) -> String {
        var out = ""
        for l in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty {
            if out.isEmpty { out = l }
            else if l.range(of: "^[A-Ea-e]\\s?[).]", options: .regularExpression) != nil { out += "\n" + l }
            else if out.hasSuffix("-"), l.first?.isLowercase == true { out.removeLast(); out += l }
            else { out += " " + l }
        }
        return out
    }
}
