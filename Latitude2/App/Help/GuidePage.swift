import LatitudeKit
import SwiftUI

/// Settings › Help guide: the topics, each opening on its moving example and its steps, then the questions people ask.
struct GuidePage: View {
    let foldable: Bool
    let replayTour: () -> Void

    private var groups: [(title: String, topics: [Guide.Topic])] {
        let all = Guide.shown(foldable: foldable)
        #if DEBUG   // LAT2_GUIDE="Colour" shows only that topic, open, for screenshots
        if let one = ProcessInfo.processInfo.environment["LAT2_GUIDE"] { return Guide.groups.map { ($0.title, $0.topics.filter { $0.title == one }) }.filter { !$0.1.isEmpty } }
        #endif
        return all
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup {
                Button(action: replayTour) {
                    HStack(spacing: 14) {
                        Duck().frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Take the tour").font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                            Text("Gerald shows you round.").font(.subheadline).foregroundStyle(ControlStyle.muted)
                        }
                        Spacer(minLength: 8)
                        CameraMark(.forward, size: 18).foregroundStyle(ControlStyle.muted)
                    }
                    .padding(.vertical, 10).contentShape(.rect)
                }
                .buttonStyle(PressStyle(click: .tick))
                .accessibilityElement(children: .combine).accessibilityHint("Closes Settings")
            }
            ForEach(groups, id: \.title) { group in
                section(group.title) { ForEach(group.topics) { TopicRow(topic: $0) } }
            }
            section("Questions") {
                ForEach(AppInfo.support) { q in
                    DisclosureGroup {
                        Text(q.body).foregroundStyle(ControlStyle.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14)
                    } label: {
                        Text(q.title).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text).multilineTextAlignment(.leading).padding(.vertical, 14)
                    }
                    .disclosureGroupStyle(AnswerStyle())
                }
            }
        }
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).galleryLabel().padding(.horizontal, 16).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
            SettingsGroup(content: rows)
        }
    }
}

private struct TopicRow: View {
    let topic: Guide.Topic
    @State private var open: Bool
    @State private var inSight = false        // an example scrolled away stops playing

    init(topic: Guide.Topic) {
        self.topic = topic
        #if DEBUG
        _open = State(initialValue: ProcessInfo.processInfo.environment["LAT2_GUIDE"] == topic.title)
        #else
        _open = State(initialValue: false)
        #endif
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack { if inSight { TourDemo(demo: topic.demo) } else { Color.clear } }
                    .frame(height: 290).frame(maxWidth: .infinity)
                    .background(FirstRunScreen.stage, in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: 14))
                    .onScrollVisibilityChange(threshold: 0.05) { inSight = $0 }
                    .accessibilityHidden(true)       // the steps say it
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(topic.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(i + 1)").font(Barrel.title(17)).foregroundStyle(Color.accent).frame(minWidth: 14)
                            Text(step).foregroundStyle(ControlStyle.text).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(topic.tip).font(.subheadline).foregroundStyle(ControlStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 18)
        } label: {
            HStack(spacing: 14) {
                CameraMark(topic.mark, size: CameraMark.row).foregroundStyle(open ? Color.accent : ControlStyle.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                    Text(topic.line).font(.subheadline).foregroundStyle(ControlStyle.muted)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 12)
        }
        .disclosureGroupStyle(AnswerStyle())
    }
}
