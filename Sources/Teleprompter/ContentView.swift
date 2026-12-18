import SwiftUI

private let sampleText = """
Hola a todos, bienvenidos. Este es un ejemplo de texto para el teleprompter.
Pega aquí tu guion, pulsa Iniciar y empieza a hablar. El texto avanzará solo mientras lees en voz alta.
Puedes usar las flechas del teclado para moverte manualmente si lo necesitas.
"""

struct ContentView: View {
    @AppStorage("scriptText") private var text = sampleText
    @AppStorage("fontSize") private var fontSize = 44.0
    @AppStorage("localeID") private var localeID = "es-ES"
    @AppStorage("mirror") private var mirror = false

    @StateObject private var listener = SpeechListener()
    @StateObject private var state = PrompterState()

    var body: some View {
        Group {
            if state.prompting { prompter } else { editor }
        }
        .onAppear {
            let state = self.state
            listener.onTranscript = { gen, transcript in
                state.hear(task: gen, transcript: transcript)
            }
            replayIfRequested()
        }
    }

    // MARK: - Editor

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                Text("Nubara Teleprompter").font(.title2.bold())
            }
            TextEditor(text: $text)
                .font(.system(size: 16))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Picker("Idioma", selection: $localeID) {
                    Text("Español (España)").tag("es-ES")
                    Text("Español (México)").tag("es-MX")
                    Text("Español (EE. UU.)").tag("es-US")
                    Text("English (US)").tag("en-US")
                }
                .frame(width: 240)
                Spacer()
                Button("Iniciar") { startPrompting() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .padding(.top, 16)
    }

    // MARK: - Prompter

    /// Space for the window's traffic-light buttons; text starts right below.
    private let topInset: CGFloat = 28

    private var currentSegment: Int { state.script.segmentIndex(forWord: state.current) }

    private var prompter: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: fontSize * 0.35) {
                            ForEach(state.script.segments) { seg in
                                Text(attributed(seg))
                                    .font(.system(size: fontSize, weight: .semibold))
                                    .lineSpacing(fontSize * 0.15)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.bottom, seg.endsParagraph ? fontSize * 0.6 : 0)
                                    .id(seg.id)
                                    .onTapGesture { state.jump(to: seg.range.lowerBound) }
                            }
                            Color.clear.frame(height: geo.size.height)
                        }
                        .padding(.horizontal, 60)
                    }
                    .padding(.top, topInset)
                    .onChange(of: currentSegment) { _, seg in
                        withAnimation(.easeInOut(duration: 0.6)) {
                            proxy.scrollTo(seg, anchor: .top)
                        }
                    }
                    .onAppear { proxy.scrollTo(currentSegment, anchor: .top) }
                }
                // reading guide
                Rectangle()
                    .fill(Color.yellow.opacity(0.5))
                    .frame(width: 8, height: fontSize * 1.2)
                    .position(x: 20, y: topInset + fontSize * 0.6)
            }
            .scaleEffect(x: mirror ? -1 : 1, y: 1)

            controls
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(segments: 1); return .handled }
        .onKeyPress(.rightArrow) { state.jump(to: state.current + 1); return .handled }
        .onKeyPress(.upArrow) { move(segments: -1); return .handled }
        .onKeyPress(.leftArrow) { state.jump(to: state.current - 1); return .handled }
        .onKeyPress(.escape) { stopPrompting(); return .handled }
        .onChange(of: state.current) { _, pos in
            // Reached the end of the script: stop listening and show the feedback.
            if pos > 0 && pos == state.script.words.count {
                listener.stop()
                state.showResults = true
            }
        }
        .sheet(isPresented: $state.showResults) {
            ResultsView(
                state: state,
                localeID: localeID,
                onReread: {
                    state.showResults = false
                    state.jump(to: 0)
                    listener.start(localeID: localeID)
                },
                onClose: { state.showResults = false }
            )
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button { stopPrompting() } label: { Label("Editar", systemImage: "pencil") }
            Button {
                listener.isListening ? listener.stop() : listener.start(localeID: localeID)
            } label: {
                Label(listener.isListening ? "Pausar" : "Escuchar",
                      systemImage: listener.isListening ? "mic.fill" : "mic.slash")
            }
            .tint(listener.isListening ? .red : nil)
            Button { state.jump(to: 0) } label: { Label("Reiniciar", systemImage: "arrow.counterclockwise") }
            Button {
                listener.stop()
                state.showResults = true
            } label: { Label("Resultados", systemImage: "checklist") }
            Toggle("Espejo", isOn: $mirror).toggleStyle(.button)
            HStack(spacing: 4) {
                Image(systemName: "textformat.size")
                Slider(value: $fontSize, in: 20...120).frame(width: 120)
            }
            Spacer()
            Text(listener.errorMessage ?? listener.heard.split(separator: " ").suffix(6).joined(separator: " "))
                .font(.caption)
                .foregroundStyle(listener.errorMessage == nil ? Color.gray : Color.orange)
                .lineLimit(2)
                .frame(maxWidth: 320, alignment: .trailing)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.75))
        .environment(\.colorScheme, .dark)
    }

    private func attributed(_ seg: Segment) -> AttributedString {
        var result = AttributedString()
        for i in seg.range {
            var piece = AttributedString(state.script.words[i].text + " ")
            if i < state.current {
                switch state.results[i] {
                case .missed?: piece.foregroundColor = .red.opacity(0.75)
                case .close?: piece.foregroundColor = .orange.opacity(0.7)
                default: piece.foregroundColor = .gray.opacity(0.45)
                }
            } else if i == state.current {
                piece.foregroundColor = .yellow
            } else {
                piece.foregroundColor = .white
            }
            result += piece
        }
        return result
    }

    // MARK: - Actions

    private func startPrompting() {
        state.load(text)
        state.prompting = true
        listener.start(localeID: localeID)
    }

    /// Debug: `--replay <log>` feeds a recorded session's transcripts and shows the results.
    private func replayIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--replay"), i + 1 < args.count,
              let log = try? String(contentsOfFile: args[i + 1], encoding: .utf8) else { return }
        state.load(text)
        state.prompting = true
        for line in log.split(separator: "\n") where line.contains(" HEAR task=") {
            let after = String(line).components(separatedBy: " HEAR task=")[1]
            guard let task = Int(after.prefix { $0.isNumber }) else { continue }
            let transcript = after.drop { $0.isNumber }.dropFirst().components(separatedBy: " | new=")[0]
            state.hear(task: task, transcript: transcript)
        }
        state.showResults = true
    }

    private func stopPrompting() {
        listener.stop()
        state.prompting = false
    }

    private func move(segments delta: Int) {
        let target = min(max(currentSegment + delta, 0), state.script.segments.count - 1)
        guard state.script.segments.indices.contains(target) else { return }
        state.jump(to: state.script.segments[target].range.lowerBound)
    }
}

final class PrompterState: ObservableObject {
    @Published var prompting = false
    @Published private var follower = Follower(script: Script(""))

    @Published var showResults = false

    var script: Script { follower.script }
    /// Index of the next word to be read.
    var current: Int { follower.current }
    var results: [Int: WordResult] { follower.results }
    var heardInstead: [Int: String] { follower.heardInstead }

    func load(_ text: String) {
        clearDebugLog()
        follower = Follower(script: Script(text))
    }

    /// Manual move (arrows, click, restart).
    func jump(to index: Int) {
        follower.jump(to: index)
    }

    func hear(task: Int, transcript: String) {
        let before = follower.current
        let fresh = follower.hear(task: task, transcript: transcript)
        if !fresh.isEmpty {
            debugLog("HEAR task=%d %@ | new=%@ | %d -> %d", task, transcript, fresh.joined(separator: " "), before, follower.current)
        }
    }
}
