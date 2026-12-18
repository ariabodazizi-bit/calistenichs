import SwiftUI
import UIKit

struct SyncError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

/// Uploads the Claude summary + raw data to a private GitHub repo.
@MainActor
final class GitHubSync: ObservableObject {
    static let shared = GitHubSync()

    @Published var token: String { didSet { UserDefaults.standard.set(token, forKey: "gh.token") } }
    @Published var repo: String { didSet { UserDefaults.standard.set(repo, forKey: "gh.repo") } }
    @Published var status = ""
    @Published var lastSync: Date? { didSet { UserDefaults.standard.set(lastSync, forKey: "gh.last") } }

    private var pending: Task<Void, Never>?
    private var uploaded: [String: Int] = [:]

    init() {
        token = UserDefaults.standard.string(forKey: "gh.token") ?? ""
        repo = UserDefaults.standard.string(forKey: "gh.repo") ?? "ariabodazizi-bit/10of10-data"
        lastSync = UserDefaults.standard.object(forKey: "gh.last") as? Date
    }

    var isConfigured: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty && repo.contains("/") }

    func schedule(_ store: Store, delay: Double = 4) {
        guard isConfigured else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            await self?.syncNow(store)
        }
    }

    func syncInBackground(_ store: Store) {
        guard isConfigured else { return }
        pending?.cancel()
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        let id = bg
        Task {
            await syncNow(store)
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    func syncNow(_ store: Store, force: Bool = false) async {
        guard isConfigured else { status = "Not set up"; return }
        if force { uploaded = [:] }
        let files: [(String, Data)] = [
            ("10of10-summary.md", Data(store.claudeSummary().utf8)),
            ("10of10-data.json", store.exportData()),
        ]
        status = "Syncing…"
        do {
            for (path, data) in files {
                // Summary has a "Generated" line; hash without it so opening the app doesn't re-upload unchanged data.
                let key = String(decoding: data, as: UTF8.self).split(separator: "\n").filter { !$0.hasPrefix("Generated:") }.joined().hashValue
                if uploaded[path] == key { continue }
                try await put(path: path, data: data)
                uploaded[path] = key
            }
            lastSync = Date()
            status = "Synced ✓"
        } catch {
            status = error.localizedDescription
        }
    }

    private func request(_ path: String, method: String, body: Data? = nil) -> URLRequest {
        let r = repo.trimmingCharacters(in: .whitespaces)
        var q = URLRequest(url: URL(string: "https://api.github.com/repos/\(r)/contents/\(path)")!)
        q.httpMethod = method
        q.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        q.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        q.cachePolicy = .reloadIgnoringLocalCacheData
        if let body {
            q.httpBody = body
            q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return q
    }

    private func put(path: String, data: Data) async throws {
        var sha: String?
        let (d, resp) = try await URLSession.shared.data(for: request(path, method: "GET"))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200:
            sha = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["sha"] as? String
        case 404:
            break // new file (or repo not reachable: PUT will tell)
        case 401:
            throw SyncError("Token is wrong or expired")
        case 403:
            throw SyncError("Token can't access this repo")
        default:
            throw SyncError("GitHub error \(code)")
        }
        var body: [String: Any] = ["message": "10/10 sync", "content": data.base64EncodedString()]
        if let sha { body["sha"] = sha }
        let (d2, r2) = try await URLSession.shared.data(for: request(path, method: "PUT", body: try JSONSerialization.data(withJSONObject: body)))
        let c2 = (r2 as? HTTPURLResponse)?.statusCode ?? 0
        guard c2 == 200 || c2 == 201 else {
            if c2 == 404 { throw SyncError("Repo not found, or the token has no access to it") }
            let m = (try? JSONSerialization.jsonObject(with: d2) as? [String: Any])?["message"] as? String
            throw SyncError("GitHub error \(c2)\(m.map { ": \($0)" } ?? "")")
        }
    }
}

struct SyncSettingsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var sync = GitHubSync.shared
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Your data uploads to a private GitHub repo by itself, so Claude can read it with the GitHub connector.")
                            .foregroundStyle(.secondary)
                        SectionTitle(text: "Private repo (owner/name)")
                        TextField("owner/repo", text: $sync.repo)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        SectionTitle(text: "GitHub token")
                        SecureField("github_pat_…", text: $sync.token)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        Button {
                            Task { await sync.syncNow(store, force: true) }
                        } label: {
                            Label("Save & sync now", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Capsule().fill(Theme.accent)).foregroundStyle(.white)
                        }.buttonStyle(.plain).disabled(!sync.isConfigured)
                        if !sync.status.isEmpty { Text(sync.status).font(.subheadline.weight(.semibold)) }
                        if let l = sync.lastSync {
                            Text("Last sync: \(l.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(18)
                }
            }
            .navigationTitle("Claude sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
