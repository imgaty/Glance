//
//  GlanceLive.swift
//  GlanceLive
//
//  Created by Gaty on 24/12/2026.
//

import SwiftUI
import WidgetKit

/// What's in the welcome tour's Live Activities in the menu bar, for macOS to draw there (see `TourActivity`): in the
/// pill, what macOS's own have for each, and on the card it opens to, the same with its words and its buttons.
@main
struct GlanceLive: WidgetBundle {
    var body: some Widget {
        if #available(macOS 27.3, *) { TourLive() }
    }
}

@available(macOS 27.3, *)
struct TourLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TourActivity.self) { context in
            TourLiveCard(activity: context.attributes, state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { TourLiveCard(activity: context.attributes, state: context.state) }
            } compactLeading: {
                TourLiveStart(activity: context.attributes, state: context.state)
            } compactTrailing: {
                TourLiveEnd(activity: context.attributes, state: context.state)
            } minimal: {
                TourLiveStart(activity: context.attributes, state: context.state)
            }
        }
    }
}
