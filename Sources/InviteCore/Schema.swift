import FoundationModels
import Foundation

// The output schema for the on-device model, written by hand.
//
// Normally this would be `@Generable struct ... { @Guide(...) var ... }`. Those are Swift macros, and the
// macro plugin (FoundationModelsMacros) ships only with full Xcode. With the Command Line Tools alone,
// we conform to `Generable` directly: a `generationSchema`, an `init(_ GeneratedContent)` and a
// `generatedContent`. The property order below is the order the model writes them in, so the message
// type comes first: deciding that early steers the rest of the answer.
//
// Every text field asks the model to COPY what is written. Converting dates and times is done in Swift
// (DateResolver, TimeParser), and Checks verifies the copies against the message.

public struct RawRead: Generable, Sendable, Equatable {
    public var messageType: String
    public var meetings: [RawMeeting]

    public static let messageTypes = ["invite", "reschedule", "cancellation", "other"]

    public init(messageType: String, meetings: [RawMeeting]) {
        self.messageType = messageType
        self.meetings = meetings
    }

    public static var generationSchema: GenerationSchema {
        GenerationSchema(
            type: RawRead.self,
            description: "Meetings in a pasted work message",
            properties: [
                .init(name: "messageType",
                      description: "invite: sets up a new meeting. reschedule: moves or postpones an existing meeting. cancellation: calls off a meeting. other: chat, updates or anything that is not about a meeting.",
                      type: String.self,
                      guides: [.anyOf(messageTypes)]),
                .init(name: "meetings",
                      description: "One entry per meeting. Agenda points of one meeting are NOT separate meetings. Empty for other.",
                      type: [RawMeeting].self),
            ])
    }

    public init(_ content: GeneratedContent) throws {
        messageType = try content.value(String.self, forProperty: "messageType")
        meetings = try content.value([RawMeeting].self, forProperty: "meetings")
    }

    public var generatedContent: GeneratedContent {
        GeneratedContent(properties: ["messageType": messageType, "meetings": meetings])
    }
}

public struct RawMeeting: Generable, Sendable, Equatable, Codable {
    public var title = ""
    public var dateText = ""
    public var startText = ""
    public var endText = ""
    public var oldDateText = ""
    public var oldStartText = ""
    public var venue = ""
    public var link = ""
    public var meetingID = ""
    public var passcode = ""
    public var organiser = ""
    public var participants = ""
    public var agenda = ""

    public init() {}

    static let fields: [(String, String)] = [
        ("title", "The meeting subject as written, e.g. a bold heading or Subject line. Not a date, not a greeting."),
        ("dateText", "The meeting date copied exactly from the message. For a reschedule, the NEW date. Empty if none."),
        ("startText", "The start time copied exactly, e.g. 3.30pm. For a reschedule, the NEW time. Empty if none."),
        ("endText", "The end time copied exactly, or empty."),
        ("oldDateText", "Reschedule only: the earlier date as written. Otherwise empty."),
        ("oldStartText", "Reschedule only: the earlier time as written. Otherwise empty."),
        ("venue", "Room or place as written, or empty."),
        ("link", "Online meeting link, or empty."),
        ("meetingID", "Meeting ID, or empty."),
        ("passcode", "Passcode or password, or empty."),
        ("organiser", "Who called the meeting, or empty."),
        ("participants", "Names of attendees, comma separated, or empty."),
        ("agenda", "Agenda points or other notes, or empty."),
    ]

    public static var generationSchema: GenerationSchema {
        GenerationSchema(
            type: RawMeeting.self,
            description: "One meeting",
            properties: fields.map { .init(name: $0.0, description: $0.1, type: String.self) })
    }

    public init(_ content: GeneratedContent) throws {
        let v = { (k: String) in (try? content.value(String.self, forProperty: k)) ?? "" }
        title = v("title"); dateText = v("dateText"); startText = v("startText"); endText = v("endText")
        oldDateText = v("oldDateText"); oldStartText = v("oldStartText"); venue = v("venue"); link = v("link")
        meetingID = v("meetingID"); passcode = v("passcode"); organiser = v("organiser")
        participants = v("participants"); agenda = v("agenda")
    }

    public var generatedContent: GeneratedContent {
        GeneratedContent(properties: [
            "title": title, "dateText": dateText, "startText": startText, "endText": endText,
            "oldDateText": oldDateText, "oldStartText": oldStartText, "venue": venue, "link": link,
            "meetingID": meetingID, "passcode": passcode, "organiser": organiser,
            "participants": participants, "agenda": agenda,
        ])
    }
}
