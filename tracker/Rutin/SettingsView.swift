import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var sync = GitHubSync.shared
    @ObservedObject private var brain = AssistantBrain.shared
    @State private var importing = false
    @State private var msg: String?

    var exportURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("10of10-backup.json")
        try? store.exportData().write(to: u)
        return u
    }

    var summaryURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("10of10-summary.md")
        try? store.claudeSummary().write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { TenSettings() } label: { row("Ten", "bubble.left.fill", brain.hasAI ? "Online" : "Offline") }
                    NavigationLink { SyncSettingsView() } label: { row("Auto-sync for Claude", "icloud.fill", sync.isConfigured ? "On" : "Off") }
                    ShareLink(item: summaryURL) { Label("Share summary", systemImage: "square.and.arrow.up") }
                }.listRowBackground(Theme.card)
                Section {
                    ShareLink(item: exportURL) { Label("Save a backup", systemImage: "arrow.up.doc.fill") }
                    Button { importing = true } label: { Label("Restore a backup", systemImage: "arrow.down.doc.fill") }
                    if let msg { Text(msg).font(.footnote).foregroundStyle(.secondary) }
                }.listRowBackground(Theme.card)
                Section {
                    NavigationLink { FreshStartView(isUpdate: false) } label: { Label("Start over", systemImage: "arrow.counterclockwise") }
                } footer: { Text("Clears your hours and ratings so today is day one. You choose what stays.") }
                    .listRowBackground(Theme.card)
            }
            .foregroundStyle(Theme.ivory)
            .scrollContentBackground(.hidden)
            .background(Theme.ink)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
                do {
                    let u = try r.get()
                    let ok = u.startAccessingSecurityScopedResource()
                    defer { if ok { u.stopAccessingSecurityScopedResource() } }
                    try store.importData(Data(contentsOf: u))
                    msg = "Backup restored."
                } catch { msg = "That file couldn't be restored: \(error.localizedDescription)" }
            }
        }
        .preferredColorScheme(.dark)
    }

    func row(_ t: String, _ icon: String, _ state: String) -> some View {
        HStack { Label(t, systemImage: icon); Spacer(); Text(state).foregroundStyle(.secondary) }
    }
}

/// Makes today day one. Shown once after the update, and from Settings.
struct FreshStartView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let isUpdate: Bool
    @State private var keepPlan = true
    @State private var keepAgenda = true

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TenFace(size: 96, mood: .happy).frame(maxWidth: .infinity).padding(.top, 36)
                    Text("Today is day one").font(.display(38)).foregroundStyle(Theme.ivory)
                    Text("Your logged hours, ratings, daily notes and streak start from zero.").foregroundStyle(.secondary)
                    Card {
                        VStack(spacing: 14) {
                            Toggle("Keep my weekly plan", isOn: $keepPlan)
                            Toggle("Keep my agenda", isOn: $keepAgenda)
                        }.tint(Theme.crimson)
                    }
                    Text("Your plan stays open today so you can fix it. After that it opens every Sunday. A copy of the old data is saved in the Files app, in the 10/10 folder.").font(.footnote).foregroundStyle(.secondary)
                    PrimaryButton(title: "Start today") { store.startFresh(keepPlan: keepPlan, keepAgenda: keepAgenda); dismiss() }
                    if isUpdate {
                        Button("Keep my old hours") { store.keepHistory(); dismiss() }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }.padding(22)
            }
        }
        .interactiveDismissDisabled(isUpdate)
        .preferredColorScheme(.dark)
    }
}
