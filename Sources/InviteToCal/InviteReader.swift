import FoundationModels
import Foundation

// Written by hand instead of with @Generable: the macro plugin ships with full Xcode,
// and this Mac has only the Command Line Tools.

struct InviteResult: Generable {
    var meetings: [Meeting]

    static var generationSchema: GenerationSchema {
        GenerationSchema(
            type: InviteResult.self,
            description: "Meeting invites found in a pasted message",
            properties: [
                .init(name: "meetings",
                      description: "One entry per meeting. Empty if the text is not a meeting invite.",
                      type: [Meeting].self)
            ])
    }

    init(_ content: GeneratedContent) throws {
        meetings = try content.value([Meeting].self, forProperty: "meetings")
    }

    var generatedContent: GeneratedContent {
        GeneratedContent(properties: ["meetings": meetings])
    }
}

struct Meeting: Generable {
    var title: String
    var dateText: String
    var startTime: String
    var endTime: String
    var location: String
    var link: String
    var notes: String
    /// YYYY-MM-DD, worked out from dateText by DateResolver (the model does not supply it).
    var date = ""

    static var generationSchema: GenerationSchema {
        GenerationSchema(
            type: Meeting.self,
            description: "One meeting",
            properties: [
                .init(name: "title", description: "What the meeting is about, short, without attendee names or greetings", type: String.self),
                .init(name: "dateText", description: "The date exactly as written in the message, for example 'Wednesday, December 30' or '25/12/2026', or 'tomorrow'. Empty if none.", type: String.self),
                .init(name: "startTime", description: "Start time in 24-hour HH:mm", type: String.self),
                .init(name: "endTime", description: "End time in 24-hour HH:mm, or empty if not given", type: String.self),
                .init(name: "location", description: "Physical venue or room, or empty", type: String.self),
                .init(name: "link", description: "Online meeting link, or empty", type: String.self),
                .init(name: "notes", description: "Other useful details such as meeting ID, passcode, agenda or participants, or empty", type: String.self),
            ])
    }

    init(_ content: GeneratedContent) throws {
        title = try content.value(String.self, forProperty: "title")
        dateText = try content.value(String.self, forProperty: "dateText")
        startTime = try content.value(String.self, forProperty: "startTime")
        endTime = try content.value(String.self, forProperty: "endTime")
        location = try content.value(String.self, forProperty: "location")
        link = try content.value(String.self, forProperty: "link")
        notes = try content.value(String.self, forProperty: "notes")
    }

    var generatedContent: GeneratedContent {
        GeneratedContent(properties: [
            "title": title,
            "dateText": dateText,
            "startTime": startTime,
            "endTime": endTime,
            "location": location,
            "link": link,
            "notes": notes,
        ])
    }
}

enum InviteReader {
    static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "This Mac does not support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings, then try again."
        case .unavailable(.modelNotReady):
            return "The on-device model is still getting ready. Try again in a few minutes."
        @unknown default:
            return "The on-device model is not available right now."
        }
    }

    static func read(_ text: String, today: Date = .now) async throws -> [Meeting] {
        let session = LanguageModelSession(instructions: instructions(today: today))
        let response = try await session.respond(
            to: "Message:\n\(text)",
            generating: InviteResult.self,
            options: GenerationOptions(samplingMode: .greedy))
        // The model sometimes invents meetings for chit-chat. Keep only meetings whose date is written in the message.
        return response.content.meetings
            .filter { isGrounded($0.dateText, in: text) }
            .map { meeting in
                var m = meeting
                m.date = DateResolver.iso(from: m.dateText, today: today) ?? ""
                return m
            }
    }

    private static func isGrounded(_ dateText: String, in text: String) -> Bool {
        let key = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let wanted = key(dateText)
        return !wanted.isEmpty && key(text).contains(wanted)
    }

    private static func instructions(today: Date) -> String {
        let weekday = DateFormatter()
        weekday.locale = Locale(identifier: "en_US_POSIX")
        weekday.dateFormat = "EEEE"
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd"
        return """
        Today is \(weekday.string(from: today)), \(iso.string(from: today)).
        The text was copied from WhatsApp. It may be a forwarded message, may have timestamps, \
        names, list numbers or emojis, and may hold several meetings or a PDF agenda.
        Find every meeting invite in it. For each meeting, copy the date exactly as written into dateText \
        (for example "Wednesday, December 30", "25/12/2026", "tomorrow"). Do not convert or calculate dates. \
        Give title as what the meeting is about (for example "Data policy draft review"), without attendee \
        names, greetings or "please join".
        Put names of people attending in notes, labelled "Participants:".
        Times may be written as 12 PM, 3.30pm, 1530 hrs or 15:30. Output 24-hour HH:mm. A bare time \
        between 8 and 11 is morning, 12 is noon, and 1 to 7 is afternoon.
        Copy titles, venues, links and meeting IDs exactly as written. Never invent details: leave a field \
        empty when the message does not give it. If the message is not an invite (chit-chat, a reschedule, \
        or a cancellation), return no meetings.
        """
    }
}
