// EarsonicsCore/Messages.swift
import Foundation
import Observation

/// A short message shown at the bottom of the screen for a few seconds —
/// the outcome of an action ("Added to …"), or why it failed — so nothing
/// fails silently. Shown once, at the app root (`ContentView`).
@MainActor
@Observable
public final class Messages {
    public static let shared = Messages()

    public private(set) var banner: String?
    /// Also confirm actions that succeed quietly, such as favouriting. The
    /// iPhone/iPad app turns this on; on Apple TV the focused button shows
    /// the change.
    public var confirmsActions = false
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    public func show(_ message: String) {
        hideTask?.cancel()
        banner = message
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.banner = nil
        }
    }

    /// Confirms an action that succeeded, if the app wants that (see
    /// `confirmsActions`).
    public func showConfirmation(_ message: String) {
        if confirmsActions { show(message) }
    }

    /// "Couldn't <action>." plus the reason, for a failed action. A request
    /// that was cancelled (e.g. a search superseded by more typing, or a
    /// screen closed mid-load) isn't a failure and shows nothing.
    public func showFailure(_ action: String, _ error: Error, file: String = #fileID, line: Int = #line) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        ProblemLog.shared.noteFailure(action, error, file: file, line: line)
        show("Couldn’t \(action). \(error.localizedDescription)")
    }
}
