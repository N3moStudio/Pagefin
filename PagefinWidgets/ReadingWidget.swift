import ActivityKit
import SwiftUI
import WidgetKit

struct ReadingWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReadingProgress.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Pagefin · Reading text", systemImage: "text.viewfinder").font(.headline)
                    Spacer()
                    Text("\(context.state.completed) of \(context.attributes.count)").monospacedDigit()
                }
                ProgressView(value: Double(context.state.completed), total: Double(context.attributes.count))
            }.padding(18).activityBackgroundTint(.black.opacity(0.8)).foregroundStyle(.white).tint(.mint)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("Reading text", systemImage: "text.viewfinder") }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.completed)/\(context.attributes.count)")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: Double(context.state.completed), total: Double(context.attributes.count)).tint(
                        .mint)
                }
            } compactLeading: {
                Image(systemName: "text.viewfinder").foregroundStyle(.mint)
            } compactTrailing: {
                Text("\(context.state.completed)/\(context.attributes.count)").monospacedDigit()
            } minimal: {
                Image(systemName: "text.viewfinder")
            }
        }
    }
}
