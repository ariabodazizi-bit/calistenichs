import SwiftUI

struct ListView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            Page {
                if store.problems.isEmpty {
                    Text("Problems you add show up here, sorted by subject.").foregroundStyle(.secondary)
                }
                ForEach(store.topicStats()) { t in
                    SectionTitle(Topics.show(t.topic))
                    ForEach(store.problems.filter { $0.topic == t.topic }) { p in
                        NavigationLink(value: p.id) { ProblemRow(p: p) }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Mistakes").toolbar { AreaMenu() }
            .navigationDestination(for: UUID.self) { ProblemView(id: $0) }
        }
    }
}

struct TopicsView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let stats = store.topicStats()
        let top = max(1, stats.first?.misses ?? 1)
        NavigationStack {
            Page {
                if let worst = stats.first {
                    Text("Study \(Topics.show((stats.first { $0.topic != Topics.other } ?? worst).topic)) first").font(.display(24)).foregroundStyle(Theme.ivory)
                    Text("Counted from the problems you saved and the quizzes you got wrong.").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(stats) { t in
                        Card {
                            HStack {
                                Label(Topics.show(t.topic), systemImage: Topics.icon(t.topic)).font(.headline).foregroundStyle(Theme.ivory)
                                Spacer()
                                Text("\(t.misses)").font(.display(22)).foregroundStyle(Theme.ivory)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.raised)
                                    Capsule().fill(Theme.crimson).frame(width: max(8, g.size.width * Double(t.misses) / Double(top)))
                                }
                            }.frame(height: 8).accessibilityHidden(true)
                            Text(detail(t)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    Text("Save a few problems and you'll see which subjects to study first.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Weak spots").toolbar { AreaMenu() }
        }
    }
    private func detail(_ t: TopicStat) -> String {
        let a = t.saved == 1 ? "1 saved problem" : "\(t.saved) saved problems"
        return t.quizzes == 0 ? a + ", no quizzes yet" : a + ", \(t.quizzes - t.wrong) of \(t.quizzes) quizzes right"
    }
}
