import SwiftUI

struct TenView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var brain = AssistantBrain.shared
    @Environment(\.dismiss) var dismiss
    @State private var input = ""
    @State private var showSettings = false
    @State private var happy = false
    @FocusState private var focused: Bool

    var ideas: [(String, String)] {
        var s = [("sun.max.fill", "What should I do today?"), ("bell.fill", "What's coming up?"), ("minus.circle.fill", "I logged too much time"), ("person.2.fill", "Add a meeting")]
        if !store.isPlanLocked { s.insert(("square.grid.2x2.fill", "Plan my week with me"), at: 1) }
        return s
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                VStack(spacing: 0) {
                    if brain.lines.isEmpty { empty } else { chat }
                    inputBar
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                if !brain.lines.isEmpty {
                    ToolbarItem(placement: .principal) { TenFace(size: 38, mood: brain.thinking ? .thinking : .idle) }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("New chat", systemImage: "square.and.pencil") { withAnimation(.snappy) { brain.reset() } }
                        Toggle("Read answers aloud", systemImage: "speaker.wave.2.fill", isOn: $brain.speak)
                        Button("Ten's settings", systemImage: "gearshape") { showSettings = true }
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack { TenSettings().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } } }.preferredColorScheme(.dark)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { brain.warmUp() }
    }

    var empty: some View {
        ScrollView {
            VStack(spacing: 14) {
                Button {
                    happy = true
                    Task { try? await Task.sleep(nanoseconds: 1_400_000_000); happy = false }
                } label: { TenFace(size: 150, mood: happy ? .happy : .idle) }
                    .buttonStyle(.plain).padding(.top, 34).sensoryFeedback(.impact(weight: .light), trigger: happy)
                Text(greeting).font(.display(34)).foregroundStyle(Theme.ivory).multilineTextAlignment(.center)
                Text(brain.hasAI ? "Ask me, or tell me what to change." : "I'm offline. I can still read your day, log time and add to your agenda.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 30)
                VStack(spacing: 0) {
                    ForEach(Array(ideas.enumerated()), id: \.offset) { i, s in
                        Button { pick(s.1) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: s.0).foregroundStyle(Theme.rose).frame(width: 24)
                                Text(s.1).foregroundStyle(Theme.ivory)
                                Spacer()
                            }.padding(.horizontal, 18).frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if i < ideas.count - 1 { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 56) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                .padding(.horizontal, 18).padding(.top, 14)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        case 18..<23: "Good evening"
        default: "Still up?"
        }
    }

    var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(brain.lines) { line($0) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: brain.lines) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    @ViewBuilder func line(_ l: ChatLine) -> some View {
        if l.fromUser {
            HStack {
                Spacer(minLength: 56)
                Text(l.text).padding(.horizontal, 16).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.crimson)).foregroundStyle(Theme.ivory)
            }
        } else if l.text.isEmpty {
            TypingDots()
        } else {
            Text(LocalizedStringKey(l.text)).lineSpacing(3).foregroundStyle(Theme.ivory).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message Ten", text: $input, axis: .vertical)
                .lineLimit(1...4).focused($focused)
                .padding(.leading, 18).padding(.vertical, 13)
            Button { go(input) } label: {
                Image(systemName: "arrow.up").font(.headline.weight(.bold)).foregroundStyle(Theme.ivory)
                    .frame(width: 38, height: 38).background(Circle().fill(canSend ? Theme.crimson : Theme.raised))
            }
            .buttonStyle(.plain).disabled(!canSend).padding(5).accessibilityLabel("Send")
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 25))
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    var canSend: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !brain.thinking }

    func pick(_ s: String) {
        switch s {
        case "Add a meeting": input = "Add a meeting with "; focused = true
        case "I logged too much time": input = "Remove 1 hour of physics"; focused = true
        default: go(s)
        }
    }

    func go(_ t: String) {
        input = ""
        Task { await brain.send(t, store: store) }
    }
}

struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Theme.rose).frame(width: 8, height: 8).opacity(0.35 + 0.65 * max(0, sin(t * 5 - Double(i) * 0.8)))
                }
            }
        }
        .frame(height: 22).accessibilityLabel("Ten is thinking")
    }
}

struct TenSettings: View {
    @ObservedObject var brain = AssistantBrain.shared
    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("With a free Gemini key, Ten can chat, plan your week and change anything in the app. Without one it still reads your day, logs time and adds to your agenda.").foregroundStyle(.secondary)
                    SectionTitle(text: "Gemini key (free)")
                    key("Paste your key", $brain.geminiKey)
                    Text("From aistudio.google.com, Get API key.").font(.footnote).foregroundStyle(.secondary)
                    Card { Toggle("Read answers aloud", isOn: $brain.speak).tint(Theme.crimson) }.padding(.top, 8)
                    SectionTitle(text: "Ask with Siri")
                    Text("Say \"Hey Siri, ask 10/10\", then your question. Or \"Hey Siri, what's my day in 10/10\".").foregroundStyle(.secondary)
                    SectionTitle(text: "Claude key (paid, optional)")
                    key("Only used if there is no Gemini key", $brain.apiKey)
                    if !brain.apiKey.isEmpty {
                        ForEach(AssistantBrain.models, id: \.0) { m in
                            Button { brain.model = m.0 } label: {
                                HStack { Text(m.1); Spacer(); if brain.model == m.0 { Image(systemName: "checkmark").foregroundStyle(Theme.rose) } }
                                    .foregroundStyle(Theme.ivory).padding(14)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(18)
            }
        }
        .navigationTitle("Ten")
        .navigationBarTitleDisplayMode(.inline)
    }

    func key(_ p: String, _ b: Binding<String>) -> some View {
        SecureField(p, text: b).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(14).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
    }
}
