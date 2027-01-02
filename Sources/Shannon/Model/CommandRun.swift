import Foundation

/// A command Claude gave you, run from the Reader in a terminal of its tab.
struct CommandRun: Equatable {
    /// `opened`: it started an AI, now a chat of its own.
    enum State { case running, succeeded, stillRunning, failed, opened }
    var state: State
    let runPane: UUID
    var startedAt = Date()
    /// You asked for Claude to hear about it now, without waiting for the end (a server).
    var reportNow = false
}
