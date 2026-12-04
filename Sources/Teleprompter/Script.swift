import Foundation

/// A word of the script, with its normalized form used for matching.
struct Word {
    let text: String
    let norm: String
}

/// A sentence (or paragraph piece) shown as one block on screen.
struct Segment: Identifiable {
    let id: Int
    let range: Range<Int>
    let endsParagraph: Bool
}

func normalize(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .lowercased()
        .filter { $0.isLetter || $0.isNumber }
}

struct Script {
    private(set) var words: [Word] = []
    private(set) var segments: [Segment] = []

    init(_ text: String) {
        let paragraphs = text.components(separatedBy: .newlines)
        for paragraph in paragraphs {
            let tokens = paragraph.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !tokens.isEmpty else { continue }
            var start = words.count
            for (i, token) in tokens.enumerated() {
                words.append(Word(text: token, norm: normalize(token)))
                let isLast = i == tokens.count - 1
                let endsSentence = token.last.map { ".!?:;".contains($0) } ?? false
                if endsSentence || isLast {
                    segments.append(Segment(id: segments.count, range: start..<words.count, endsParagraph: isLast))
                    start = words.count
                }
            }
        }
    }

    /// Indexes of the last word of each paragraph.
    var paragraphEnds: Set<Int> {
        Set(segments.filter(\.endsParagraph).map { $0.range.upperBound - 1 })
    }

    func segmentIndex(forWord index: Int) -> Int {
        segments.firstIndex { $0.range.contains(index) } ?? max(0, segments.count - 1)
    }
}

// MARK: - Matching spoken words to the script

private func levenshtein(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    for i in 1...a.count {
        var cur = [i] + Array(repeating: 0, count: b.count)
        for j in 1...b.count {
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        }
        prev = cur
    }
    return prev[b.count]
}

func similar(_ a: String, _ b: String) -> Bool {
    if a.isEmpty || b.isEmpty { return false }
    if a == b { return true }
    let minLen = min(a.count, b.count)
    if minLen >= 4 && (a.hasPrefix(b) || b.hasPrefix(a)) { return true }
    if minLen >= 5 && levenshtein(a, b) <= 1 { return true }
    if minLen >= 8 && levenshtein(a, b) <= 2 { return true }
    // Same stem: "technology" / "technologies", "architecture" / "architectures"
    let shared = zip(a, b).prefix { $0 == $1 }.count
    if shared >= 5 && Double(shared) >= Double(minLen) * 0.7 { return true }
    return false
}

extension Script {
    /// Big-jump recovery: if the last 3 spoken words appear in a row further ahead
    /// (within 40 words), jump there. Returns the index of that first word, or nil.
    func resync(from current: Int, spoken: [String]) -> Int? {
        guard spoken.count >= 3 else { return nil }
        let tail = Array(spoken.suffix(3))
        let lo = max(0, current)
        let hi = min(words.count, current + 40)
        guard lo + 2 < hi else { return nil }
        for i in lo..<(hi - 2) {
            if similar(words[i].norm, tail[0]) && similar(words[i + 1].norm, tail[1]) && similar(words[i + 2].norm, tail[2]) {
                return i
            }
        }
        return nil
    }
}

/// How a script word came out when it was read.
enum WordResult {
    /// Recognized exactly.
    case ok
    /// Recognized as something similar ("engine" for "engineer", "year" for "years").
    case close
    /// Not recognized: the reader got past it without the recognizer hearing it.
    case missed
}

/// Tracks the reading position from the recognizer's stream of transcripts, and records
/// how each script word was recognized (for pronunciation feedback).
///
/// The recognizer re-sends the whole transcript of the current task many times a second.
/// It appends new words, sometimes revises older ones, and after a pause may start over
/// with only the new speech. We only feed the follower genuinely new words, from the
/// current position, and never let a revision of old words cause a jump.
struct Follower {
    private(set) var script: Script
    /// Index of the next word to be read.
    private(set) var current = 0
    /// Result per script word index (only words already passed).
    private(set) var results: [Int: WordResult] = [:]
    /// What the recognizer heard instead, for `close` / `missed` words.
    private(set) var heardInstead: [Int: String] = [:]

    private var lastSpoken: [String] = []
    private var lastTask = -1
    private var lastMatched: Int?
    /// Spoken words that matched nothing since the last match.
    private var unmatched: [String] = []

    init(script: Script) { self.script = script }

    /// Manual move. Going back clears the results from there on, so the part can be re-read.
    mutating func jump(to index: Int) {
        current = min(max(index, 0), script.words.count)
        for i in results.keys where i >= current {
            results[i] = nil
            heardInstead[i] = nil
        }
        lastMatched = nil
        unmatched = []
    }

    /// Returns the words treated as new (for logging).
    @discardableResult
    mutating func hear(task: Int, transcript: String) -> [String] {
        let spoken = transcript.split(whereSeparator: \.isWhitespace)
            .map { normalize(String($0)) }
            .filter { !$0.isEmpty }
        var common = 0
        while common < spoken.count, common < lastSpoken.count, spoken[common] == lastSpoken[common] {
            common += 1
        }
        let start: Int
        if task != lastTask || (common == 0 && spoken.count < lastSpoken.count) {
            start = 0 // new task, or the transcript restarted after a pause
            unmatched = []
        } else {
            // Only appended words, plus the last word (often refined: "soft" -> "software").
            start = min(spoken.count, max(common, lastSpoken.count - 1))
        }
        lastTask = task
        lastSpoken = spoken
        let fresh = Array(spoken[start...])
        guard !fresh.isEmpty else { return [] }

        for w in fresh { consume(w) }

        if let i = script.resync(from: current, spoken: spoken) {
            for (k, j) in (i..<(i + 3)).enumerated() {
                record(match: j, heard: Array(spoken.suffix(3))[k])
            }
        }
        return fresh
    }

    // MARK: - Private

    private mutating func consume(_ w: String) {
        let words = script.words
        // A refinement or repeat of the word just matched ("engine" -> "engineer").
        if let m = lastMatched, similar(words[m].norm, w) {
            if words[m].norm == w { results[m] = .ok; heardInstead[m] = nil }
            return
        }
        // Short words ("a", "the", "and") are everywhere, so only match them close by.
        let lookahead = w.count <= 3 ? 3 : 10
        let end = min(words.count, current + lookahead)
        var j = current
        while j < end {
            if similar(words[j].norm, w) {
                record(match: j, heard: w)
                return
            }
            j += 1
        }
        unmatched.append(w)
    }

    /// Word `j` was recognized; any words between the position and `j` were not.
    private mutating func record(match j: Int, heard: String) {
        guard j >= current else { return }
        let heardText = unmatched.joined(separator: " ")
        for k in current..<j where !script.words[k].norm.isEmpty {
            results[k] = .missed
            if !heardText.isEmpty { heardInstead[k] = heardText }
        }
        if script.words[j].norm == heard {
            results[j] = .ok
        } else {
            results[j] = .close
            heardInstead[j] = heard
        }
        current = j + 1
        lastMatched = j
        unmatched = []
    }
}

// MARK: - Debug log (~/Library/Logs/Teleprompter.log, cleared on each start)

private let debugLogURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Teleprompter.log")

func clearDebugLog() {
    try? FileManager.default.removeItem(at: debugLogURL)
}

func debugLog(_ format: String, _ args: CVarArg...) {
    let line = "\(Date()) " + String(format: format, arguments: args) + "\n"
    let url = debugLogURL
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
        try? Data(line.utf8).write(to: url)
    }
}
