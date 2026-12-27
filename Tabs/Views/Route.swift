//
//  Route.swift
//  Tabs
//
//  The screens that open on top of the home screen.
//
//  PRIVACY: purely navigational. No I/O, no network.
//

import Foundation

/// A screen to push onto the home screen's navigation stack.
///
/// Links carry a route, and `ContentView` builds the screen for it. A link that
/// carries the screen itself can go away while that screen is open: a trashed
/// row leaves the list, and the trash button leaves the bar. On iOS 17, Tabs
/// then kept rebuilding the open screen and froze.
enum Route: Hashable {
    /// By id, because SwiftData gives a record a new identity on its first save.
    case subscription(UUID)
    case charges(of: UUID)
    case trash
}
