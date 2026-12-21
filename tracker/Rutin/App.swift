import SwiftUI

@main
struct TenApp: App {
    @StateObject private var store = Store.shared
    var body: some Scene {
        WindowGroup { RootView().environmentObject(store) }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    @State private var focus: Category = .study
    @State private var showTen = false
    @State private var showWelcome = false
    @State private var fixing: TimeTarget?

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "checklist", value: 0) {
                TodayView(openFocus: { focus = $0; tab = 2 }, openPlan: { tab = 1 })
            }
            Tab("Plan", systemImage: "square.grid.2x2.fill", value: 1) { PlanView() }
            Tab("Focus", systemImage: "timer", value: 2) { FocusView(kind: $focus) }
            Tab("Agenda", systemImage: "calendar", value: 3) { AgendaView() }
            Tab("Stats", systemImage: "chart.bar.fill", value: 4) { StatsView() }
        }
        .tabViewBottomAccessory {
            TenBar { if store.data.timer != nil { focus = store.data.timer!.kind; tab = 2 } else { showTen = true } }
        }
        .overlay(alignment: .top) { UndoToast() }
        .sheet(isPresented: $showTen) { TenView() }
        .sheet(isPresented: $showWelcome) { FreshStartView(isUpdate: true) }
        .sheet(item: $fixing) { TimeSheet(target: $0) }
        .tint(Theme.rose)
        .preferredColorScheme(.dark)
        .onAppear {
            if !UserDefaults.standard.bool(forKey: "demo") { Store.scheduleReminders(); Store.scheduleAgenda(store.agenda) }
            showWelcome = store.needsFreshStart
            #if targetEnvironment(simulator)
            var info = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            sysctl(&mib, 4, &info, &n, nil, 0)
            let began = info.kp_proc.p_starttime
            print("APPEARED after", Date().timeIntervalSince1970 - Double(began.tv_sec) - Double(began.tv_usec) / 1e6); fflush(stdout)
            #endif
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "selftest") { print(SelfTest.run()); fflush(stdout); exit(0) }
            let t = UserDefaults.standard.integer(forKey: "demoTab")
            if t < 5 { tab = t } else if t == 5 { showTen = true } else if t == 8 { showTen = true; Task { await AssistantBrain.shared.send("What should I do today?", store: store); await AssistantBrain.shared.send("remove 10 min of physics", store: store) } } else if t == 6 { fixing = TimeTarget(kind: .physics, day: Date()) }
            #endif
        }
        .onChange(of: store.data.agenda) { _, a in Store.scheduleAgenda(a ?? []) }
        .onReceive(store.$data.dropFirst()) { _ in GitHubSync.shared.schedule(store) }
        .onChange(of: phase) { _, p in
            if p == .active {
                store.snapshotPastPlans()
                GitHubSync.shared.schedule(store, delay: 1)
                if let t = store.data.timer { focus = t.kind; tab = 2 }
            } else {
                store.flush()
            }
            if p == .background { GitHubSync.shared.syncInBackground(store) }
        }
    }
}

/// Sits above the tab bar on every screen: Ten, or the running timer.
struct TenBar: View {
    @EnvironmentObject var store: Store
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                TenFace(size: 30)
                if let t = store.data.timer {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.label.isEmpty ? t.kind.title : t.label).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("Apps are locked").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(t.start, style: .timer).font(.headline.monospacedDigit()).foregroundStyle(t.kind.color)
                        .multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
                } else {
                    Text(hint).font(.subheadline).lineLimit(1)
                    Spacer()
                    Image(systemName: "arrow.up").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.data.timer == nil ? "Ask Ten" : "Open the running timer")
    }

    var hint: String {
        let now = Date()
        if let next = store.plan(for: now).first(where: { !store.isDone($0, on: now) }) {
            let left = next.targetMinutes - store.minutes(next, on: now)
            return next.targetMinutes > 0 ? "Next: \(next.title), \(fmtMin(left)) left" : "Next: \(next.title)"
        }
        return "Ask Ten anything"
    }
}

struct UndoToast: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ZStack {
            if let u = store.undo {
                HStack(spacing: 14) {
                    Text(u.text).font(.subheadline.weight(.medium))
                    Button("Undo") { withAnimation(.snappy) { store.undoLast() } }
                        .font(.subheadline.weight(.bold)).foregroundStyle(Theme.rose)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .glassEffect(.regular, in: .capsule)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: u.id) {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    if !Task.isCancelled, store.undo?.id == u.id { store.undo = nil }
                }
            }
        }
        .padding(.top, 4)
        .animation(.snappy, value: store.undo)
    }
}
