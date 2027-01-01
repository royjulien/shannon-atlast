import SwiftUI
import AtlastKit
import ShannonCore

// What Antigravity asks before it starts, and its questions with several answers, as the app's own.

/// Google's warning and its question about your chats. Nothing is picked for you: Return does neither.
struct AntigravityTermsCard: View {
    let terms: AntigravityStart.Terms
    @Binding var later: Bool
    let answer: (Bool) -> Void
    @State private var showsWarning = false

    var body: some View {
        if later {
            StartLater(text: "Antigravity hasn’t started. It needs your answer first.", again: "Answer") { later = false }
        } else {
            AskCard(question: "Before Antigravity starts", detail: AntigravityStart.Terms.risks) {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        Button(showsWarning ? "Hide Google’s warning" : "Read Google’s warning") { showsWarning.toggle() }.buttonStyle(.look(.quiet, height: 28)).padding(.leading, -8)
                        if showsWarning { quote(terms.warning) }
                        if let statement = terms.statement {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AntigravityStart.asks).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                                quote("What you’d agree to, in Google’s words: “\(statement)”")
                            }
                        }
                    }
                    .padding(.leading, 34) // under the words, past the circle
                    if terms.statement != nil {
                        HStack(spacing: 8) { ForEach(terms.choices, id: \.label) { choice in AnswerButton(choice.label) { answer(choice.sharing) } } }
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        Text(LocalizedStringKey(agreeing))
                            .font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Not now") { later = true }.buttonStyle(.look(.quiet, height: 28))
                        if terms.statement == nil { Button("Start Antigravity") { answer(false) }.buttonStyle(.look(.main)) }
                    }
                    .padding(.leading, 34)
                }
            }
        }
    }

    private var agreeing: String {
        (terms.statement == nil ? "Starting means you agree" : "Both start Antigravity, and mean you agree")
            + " to Google’s [Terms of Service](\(AntigravityStart.Terms.termsPage)) and [Privacy Policy](\(AntigravityStart.Terms.privacyPage))."
    }

    private func quote(_ text: String) -> some View {
        Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
}

/// Whether it may work in this folder.
struct AntigravityTrustCard: View {
    let trust: AntigravityTrust
    @Binding var later: Bool
    let yes: () -> Void

    var body: some View {
        if later {
            StartLater(text: "Antigravity didn’t start. It only works in a folder you trust.", again: "Ask again") { later = false }
        } else {
            AskCard(question: AntigravityTrust.asks, detail: AntigravityTrust.means) {
                VStack(alignment: .leading, spacing: 12) {
                    Text((trust.folder as NSString).abbreviatingWithTildeInPath).font(Look.code).foregroundStyle(.look(Look.muted)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 34).padding(.top, -6)
                    HStack(spacing: 8) { AnswerButton(AntigravityTrust.yesWords, action: yes); AnswerButton(AntigravityTrust.noWords) { later = true } }
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Left for later: it waits, and nothing of yours is read or sent.
private struct StartLater: View {
    let text: String, again: String
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VoiceRing(mode: .quiet).frame(width: 14, height: 14)
            Text(text).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(again, action: open).buttonStyle(.look(.plain, height: 28))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.look(Look.raised)))
    }
}

/// A question several answers fit: a click ticks one or takes it back, and Send sends them together.
struct SeveralBox: View {
    let ask: ClaudeAsk
    @Binding var words: String
    var leave: KeyHint?
    let press: (KeyHint) -> Void
    let tick: (DialogOption) -> Void
    let send: () -> Void

    private var count: Int { ask.options.count { $0.ticked == true } + (words.allSatisfy(\.isWhitespace) ? 0 : 1) }

    var body: some View {
        AskCard(question: ask.title, detail: [ask.note, "Pick all that fit."].compactMap { $0 }.joined(separator: "\n\n")) {
            AnswerGrid {
                ForEach(ask.options.filter(\.submits), id: \.number) { option in
                    AnswerButton(option.label, detail: ask.details[option.number], ticked: option.ticked == true) { tick(option) }
                }
            }
            if ask.ownWords != nil {
                AnswerField(prompt: AnswerField.other, text: $words, hasArrow: false) { if count > 0 { send() } }.padding(.top, -4)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if let leave { Button(leave.label) { press(leave) }.buttonStyle(.look(.quiet)) }
                Button(count == 0 ? "Send" : count == 1 ? "Send 1 answer" : "Send \(count) answers", action: send).buttonStyle(.look(.main)).disabled(count == 0)
            }
        }
    }
}
