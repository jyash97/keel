// ChangeForwarder.swift
// Layer: Features.
// Small helper: when the root AppModel changes, tell a per-screen view model's SwiftUI views to
// re-render. (In React terms: the screen view model "subscribes" to the store.)
import Foundation
import Combine

final class ChangeForwarder {
    private var subscription: AnyCancellable?

    init(from app: AppModel, to target: ObservableObjectPublisher) {
        // objectWillChange fires just before any @Published property of `app` changes.
        subscription = app.objectWillChange.sink { _ in
            target.send()
        }
    }
}
