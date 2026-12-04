import SwiftUI

/// Pronunciation feedback: which script words the recognizer did not understand.
struct ResultsView: View {
    @ObservedObject var state: PrompterState
    var localeID: String
    var onReread: () -> Void
    var onClose: () -> Void

    @StateObject private var practice = WordPractice()
    @AppStorage("speechSpeed") private var speechSpeed = 1.0

    private struct Item: Identifiable {
        let id: Int
        let word: String
        let result: WordResult
        let heard: String?
    }

    private var evaluated: [Int] {
        (0..<state.current).filter { !state.script.words[$0].norm.isEmpty && state.results[$0] != nil }
    }

    private var items: [Item] {
        evaluated.compactMap { i in
            guard let r = state.results[i], r != .ok else { return nil }
            return Item(id: i, word: state.script.words[i].text.trimmingCharacters(in: .punctuationCharacters),
                        result: r, heard: state.heardInstead[i])
        }
    }

    var body: some View {
        let total = evaluated.count
        let okCount = evaluated.filter { state.results[$0] == .ok }.count
        let closeCount = evaluated.filter { state.results[$0] == .close }.count
        let missedCount = total - okCount - closeCount

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Resultados").font(.title.bold())
                Spacer()
                if total > 0 {
                    Text("\(Int((Double(okCount) / Double(total) * 100).rounded()))% entendido")
                        .font(.title2.monospacedDigit())
                }
            }

            if total == 0 {
                Text("Todavía no hay palabras leídas.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 18) {
                    legend(.green, "Bien", okCount)
                    legend(.orange, "Parecida", closeCount)
                    legend(.red, "No se entendió", missedCount)
                    Spacer()
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                    Picker("Velocidad", selection: $speechSpeed) {
                        ForEach(Pronouncer.speeds, id: \.self) { speed in
                            Text(speedLabel(speed)).tag(speed)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Velocidad de la pronunciación")
                }
                .font(.callout)

                HSplitView {
                    ScrollView {
                        Text(fullText)
                            .font(.system(size: 18))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(minWidth: 280)

                    List(items) { item in
                        row(item)
                    }
                    .frame(minWidth: 300, idealWidth: 340)
                }
                Text("🔊 escucha la pronunciación (elige la velocidad arriba a la derecha). 🎙 dila tú y te califica. Naranja: se oyó algo parecido (por ejemplo, sin la terminación). Rojo: no se reconoció. Los nombres propios y las siglas casi siempre salen en rojo; eso no indica mala pronunciación.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Volver a leer desde el inicio") { onReread() }
                Button("Cerrar") { onClose() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 460)
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.word)
                    .font(.headline)
                    .foregroundStyle(item.result == .missed ? Color.red : Color.orange)
                Text(item.heard.map { "Se oyó: “\($0)”" } ?? "No se oyó")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let grade = practice.grades[item.id] {
                    gradeLabel(grade)
                }
            }
            Spacer()
            Button {
                Pronouncer.shared.say(item.word, localeID: localeID, speed: speechSpeed)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
            }
            .help("Escuchar la pronunciación correcta (\(speedLabel(speechSpeed)))")
            Button {
                practice.practice(id: item.id, word: item.word, localeID: localeID)
            } label: {
                Image(systemName: practice.activeID == item.id ? "waveform" : "mic.fill")
                    .foregroundStyle(practice.activeID == item.id ? Color.red : Color.accentColor)
            }
            .help("Practicar: di la palabra y te califico")
        }
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func gradeLabel(_ grade: WordPractice.Grade) -> some View {
        switch grade {
        case .listening:
            Label("Escuchando… di la palabra", systemImage: "ear")
                .font(.caption.bold()).foregroundStyle(.blue)
        case .good:
            Label("¡Bien dicho!", systemImage: "checkmark.circle.fill")
                .font(.caption.bold()).foregroundStyle(.green)
        case .close(let heard):
            Label("Casi. Se entendió: “\(heard)”", systemImage: "exclamationmark.circle.fill")
                .font(.caption.bold()).foregroundStyle(.orange)
        case .bad(let heard):
            Label(heard.isEmpty ? "No se oyó nada. Intenta otra vez" : "Otra vez. Se entendió: “\(heard)”",
                  systemImage: "xmark.circle.fill")
                .font(.caption.bold()).foregroundStyle(.red)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.bold()).foregroundStyle(.red)
        }
    }

    private func speedLabel(_ speed: Double) -> String {
        let text = speed == speed.rounded() ? String(Int(speed)) : String(speed)
        return text.replacingOccurrences(of: ".", with: ",") + "×"
    }

    private func legend(_ color: Color, _ label: String, _ count: Int) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text("\(label): \(count)")
        }
    }

    /// The part of the script read so far, colored by result.
    private var fullText: AttributedString {
        var out = AttributedString()
        for i in 0..<state.current {
            let w = state.script.words[i]
            var piece = AttributedString(w.text)
            switch state.results[i] {
            case .close?:
                piece.foregroundColor = .orange
                piece.font = .system(size: 18, weight: .semibold)
            case .missed?:
                piece.foregroundColor = .red
                piece.font = .system(size: 18, weight: .semibold)
                piece.underlineStyle = .single
            default:
                piece.foregroundColor = .primary
            }
            out += piece
            out += AttributedString(state.script.paragraphEnds.contains(i) ? "\n\n" : " ")
        }
        return out
    }
}
