//
//  InstallView.swift
//  Glance
//
//  Created by Gaty on 24/12/2026.
//

import AppKit
import SwiftUI

/// Where installing Glance is at.
@MainActor
final class InstallStage: ObservableObject {
    /// How far the notch is up through the top of the screen, by its height at rest: it comes down from there on a
    /// display without a camera.
    @Published var vanish: CGFloat = 0
    @Published var isOpen = false
    /// Its icon is over the place to drop it.
    @Published var lit = false
    /// Dropped, or on its way out: nothing more is taken.
    @Published var isTaken = false
    /// Where the icon was let go, for as long as it goes into the folder from there.
    @Published var letGo: CGPoint?
    @Published var isDone = false
    @Published var hasFailed = false
    /// How often it didn't get there: each time, the icon is back in its place.
    @Published var failures = 0
    /// In the window's points, from its top.
    var icon = CGRect.zero
    var folder = CGRect.zero
}

/// Glance opened from where it was downloaded: the notch is open with Applications in it, as the tray opens for
/// something dragged (the user, 2026-12-23: "make the entire drag like the moment of drag an item to the tray"),
/// and Glance's icon is on a card under it, to drag up.
struct InstallView: View {
    @ObservedObject var stage: InstallStage
    let card: TourCardPlace
    /// The notch at rest.
    let closed: CGSize
    /// The app that's dragged.
    let app: URL
    let act: (Act) -> Void
    @ObservedObject private var accessibility = SystemAccessibility.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Act {
        /// The drag moved.
        case dragged
        /// Without a drag: a click on the place, Return, or VoiceOver.
        case install
        case decline
        /// It's for the Finder to do.
        case showInFinder
    }

    static let side = TourPicture.size.height
    static let width = TourCard.room * 3 + side + column
    /// The window it's in, with room for its shadow.
    static let window = CGSize(width: width + OpenShadow.room * 2, height: 460)
    static let space = "install"
    private static let applications = NSWorkspace.shared.icon(forFile: "/Applications")
    private static let column = TourCard.column(for: [.install, .notInstalled], least: InstallButtons(hasFailed: true, act: { _ in }))

    /// As large as the tray's while something is dragged in.
    static func open(from closed: CGSize) -> CGSize {
        CGSize(
            width: PlayerLayout.top.size(closed: closed).width,
            height: closed.height + PlayerLayout.cameraGap + Shelf.rowHeight(wrapping: true) + PlayerLayout.padding)
    }

    var body: some View {
        let open = Self.open(from: closed), size = stage.isOpen ? open : closed
        let corners = NotchCorners(restingHeight: closed.height, radius: TimerLayout.tallHeight(closed.height) / 2)
        let shape = NotchShape(corners: corners), frame = SteppedFrame(width: size.width, height: size.height, corners: corners, least: closed)
        ZStack(alignment: .top) {
            // Under the card, which it would blur the edge of.
            Color.clear
                .modifier(frame)
                .background {
                    OpenShadow(shape: shape, height: size.height, restingHeight: closed.height, shown: stage.isOpen, blurs: !accessibility.opaque)
                }
            HangingCard(place: card, closed: closed, pushed: size.height - closed.height, width: Self.width, window: Self.window) { asking }
                // Back in the notch it's as large as that is at rest, and would be left there without it.
                .opacity(stage.isOpen ? 1 : 0)
            place
                .frame(width: open.width, height: open.height)
                .modifier(IslandReveal(hidden: !stage.isOpen))
                .modifier(frame)
                .background { shape.fill(.black) }
                .clipShape(shape)
                .modifier(Arriving(vanish: stage.vanish, height: closed.height + 2))
            if let start = stage.letGo { InstallFlight(start: start, end: stage.folder) }
        }
        .frame(width: Self.window.width, height: Self.window.height, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
        .environment(\.controlActiveState, .key)
    }

    // MARK: In the notch

    private var place: some View {
        Button {
            act(.install)
        } label: {
            DropZone(title: String(localized: "Applications"), lit: stage.lit, radius: PlayerLayout.cornerRadius - PlayerLayout.padding) {
                Image(nsImage: Self.applications)
                    .resizable()
                    .frame(width: 58, height: 58)
                    .opacity(stage.lit ? 1 : 0.7)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(Self.space))
                    } action: {
                        stage.folder = $0
                    }
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(stage.hasFailed ? nil : .defaultAction)
        .allowsHitTesting(!stage.isTaken)
        .accessibilityHint(Text("Install Glance"))
        .padding(.horizontal, PlayerLayout.padding)
        .padding(.top, closed.height + PlayerLayout.cameraGap)
        .padding(.bottom, PlayerLayout.padding)
    }

    // MARK: On the card

    private var asking: some View {
        HStack(alignment: .top, spacing: TourCard.room) {
            ZStack {
                if stage.isDone { TourCheck().transition(TourCard.turn) } else { icon.transition(TourCard.turn) }
            }
            .animation(.easeInOut(duration: 0.25), value: stage.isDone)
            .frame(width: Self.side, height: Self.side)
            VStack(alignment: .leading, spacing: 0) {
                TourText(words: stage.hasFailed ? .notInstalled : .install)
                    .id(stage.hasFailed)
                    .transition(TourCard.turn)
                Spacer(minLength: 0)
                InstallButtons(hasFailed: stage.hasFailed, act: act)
                    .opacity(stage.isTaken ? 0 : 1)
                    .allowsHitTesting(!stage.isTaken)
                    .accessibilityHidden(stage.isTaken)
                    .animation(.easeInOut(duration: 0.2), value: stage.isTaken)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .animation(.easeInOut(duration: 0.25), value: stage.hasFailed)
            .frame(width: Self.column, height: Self.side, alignment: .top)
        }
        .padding(TourCard.room)
    }

    private var icon: some View {
        TourHandle(file: app, picture: NSApp.applicationIconImage, isIcon: true, isLifted: stage.letGo != nil) { act(.dragged) }
            .id(stage.failures)
            .phaseAnimator([3.0, -3.0]) { view, lift in
                view.offset(y: reduceMotion || stage.isTaken ? 0 : lift)
            } animation: { _ in
                .easeInOut(duration: 1.1)
            }
            .frame(width: Self.side, height: Self.side)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.space))
            } action: {
                stage.icon = $0
            }
            .pointerStyle(.grabIdle)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "Glance"))
            .accessibilityAddTraits(.isImage)
    }
}

/// Under the words: leaving Glance where it is, and, should it not have gone to Applications, seeing it in the
/// Finder to drag it there.
private struct InstallButtons: View {
    let hasFailed: Bool
    let act: (InstallView.Act) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Not Now") { act(.decline) }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
            if hasFailed {
                Button("Show in Finder") { act(.showInFinder) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize()
    }
}

/// The icon on its way into the folder, from where it was let go.
struct InstallFlight: View {
    let start: CGPoint
    let end: CGRect
    @State private var isIn = false

    static let time = 0.3

    var body: some View {
        TourIcon(size: InstallView.side)
            .scaleEffect(isIn ? end.width * 0.4 / InstallView.side : 1)
            .position(isIn ? CGPoint(x: end.midX, y: end.midY) : start)
            .animation(.easeIn(duration: Self.time), value: isIn)
            .opacity(isIn ? 0 : 1)
            .animation(.easeIn(duration: Self.time * 0.4).delay(Self.time * 0.6), value: isIn)
            .onAppear { isIn = true }
            // Measured from the left in every language.
            .environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false)
    }
}

extension TourWords {
    @MainActor static var install: TourWords {
        TourWords(title: String(localized: "Install Glance"), text: String(localized: "Drag it up to Applications."))
    }
    @MainActor static var notInstalled: TourWords {
        TourWords(title: String(localized: "Couldn't install Glance"), text: String(localized: "Drag it to Applications in the Finder."))
    }

    private init(title: String, text: String) {
        (self.title, self.text, closes) = (title, text, false)
        ways = []
    }
}
