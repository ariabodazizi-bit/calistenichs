import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("gemini.key") private var key = ""
    @AppStorage("g") private var g = "9.8"
    @AppStorage("language") private var language = "problem"
    @AppStorage("quizDay") private var quizDay = 7
    @AppStorage("reminders") private var reminders = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { KeyView(first: false) {} } label: { LabeledContent("Gemini key", value: key.isEmpty ? "Missing" : "Saved") }
                } footer: { Text("On the free plan, Google may use what you send to improve its products. Keep names out of your photos.") }
                    .listRowBackground(Theme.card)
                Section {
                    Picker("Gravity (g)", selection: $g) { Text("9.8").tag("9.8"); Text("9.81").tag("9.81"); Text("10").tag("10") }
                    Picker("Explain in", selection: $language) { Text("Problem's language").tag("problem"); Text("Turkish").tag("tr"); Text("English").tag("en") }
                } footer: { Text("Gravity is only used when the problem doesn't give a value. Pick the one your class uses.") }
                    .listRowBackground(Theme.card)
                Section {
                    NavigationLink { SubjectsView() } label: { LabeledContent("\(store.area.title) subjects", value: "\(store.subjects.count)") }
                    Picker("Weekly quiz on", selection: $quizDay) { ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) } }
                    Toggle("Reminders", isOn: $reminders)
                } footer: { Text("At 17:00 on days with a quiz, and at 16:00 for the weekly quiz.") }.listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden).background(Backdrop())
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: reminders) { _, on in if on { Store.askForReminders() }; Store.scheduleReminders() }
            .onChange(of: quizDay) { Store.scheduleReminders() }
        }
    }
}

struct KeyView: View {
    let first: Bool
    var skip: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var testing = false
    @State private var message: String?

    var body: some View {
        Page {
            if first { Text("Add your free Gemini key").font(.display(32)).foregroundStyle(Theme.ivory).padding(.top, 50) }
            Text("It's the same key you use for Ten in 10/10. This app can't see it there, so paste it once here.").foregroundStyle(.secondary)
            HStack(spacing: 10) {
                SecureField("Key", text: $draft).textInputAutocapitalization(.never).autocorrectionDisabled().padding(13)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
                Button("Paste") { draft = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }.fontWeight(.semibold)
            }
            if let message { Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: message) }
            BigButton(title: testing ? "Checking the key" : "Save key") { Task { await save() } }.disabled(draft.isEmpty || testing)
            Link("Get a free key from Google", destination: URL(string: "https://aistudio.google.com/apikey")!).frame(maxWidth: .infinity, minHeight: 44)
            if first { Button("Not now", action: skip).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44) }
        }
        .navigationTitle(first ? "" : "Gemini key")
    }

    private func save() async {
        testing = true; message = nil
        defer { testing = false }
        do {
            _ = try await Gemini.models(refresh: true, using: draft)
            Gemini.key = draft
            if !first { dismiss() }
        } catch let e as AIError {
            message = e.localizedDescription.replacingOccurrences(of: " Check it in Settings.", with: " Copy it again, the whole line.")
        } catch { message = "Couldn't check the key. Is your phone online?" }
    }
}
