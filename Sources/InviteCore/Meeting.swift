import Foundation

public enum MeetingKind: String, Codable, Sendable, CaseIterable {
    case new, reschedule, cancel
}

/// What a message is, after the code checks.
public enum MessageKind: String, Codable, Sendable {
    case new, reschedule, cancel, none
}

/// The exact text the model copied, used to highlight it in the message.
public struct Evidence: Codable, Sendable, Equatable {
    public var title = ""
    public var date = ""
    public var start = ""
    public var end = ""
    public var venue = ""
    public var oldDate = ""
    public var oldStart = ""
    public init() {}
}

/// One meeting after the code checks. Dates are YYYY-MM-DD, times HH:mm, empty when unknown.
public struct ReadMeeting: Codable, Sendable, Equatable {
    public var kind: MeetingKind
    public var title = ""
    public var date = ""
    public var start = ""
    public var end = ""
    /// True when the message gave no end time and `end` is start + 1 hour.
    public var endGuessed = false
    /// Reschedules only: the slot being moved.
    public var oldDate = ""
    public var oldStart = ""
    public var venue = ""
    public var link = ""
    public var meetingID = ""
    public var passcode = ""
    public var organiser = ""
    public var participants = ""
    public var agenda = ""
    public var evidence = Evidence()

    public init(kind: MeetingKind) { self.kind = kind }
}

public struct ReadResult: Codable, Sendable {
    public var kind: MessageKind
    public var meetings: [ReadMeeting]
    /// What the checks changed or dropped, in plain words. Shown in the app and printed by reader-eval.
    public var notes: [String]
    /// The model's own answer, before the checks.
    public var raw: RawRead?

    enum CodingKeys: String, CodingKey { case kind, meetings, notes }

    public init(kind: MessageKind, meetings: [ReadMeeting], notes: [String], raw: RawRead? = nil) {
        self.kind = kind
        self.meetings = meetings
        self.notes = notes
        self.raw = raw
    }
}
