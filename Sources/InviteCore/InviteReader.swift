import FoundationModels
import Foundation

/// Reads a pasted message with the on-device model, then runs the code checks.
public enum InviteReader {
    /// Nil when the model can be used; otherwise a sentence to show.
    public static var problem: String? {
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

    public static func read(_ message: String, today: Date = .now) async throws -> ReadResult {
        let raw = try await readRaw(message, today: today)
        return Checks.apply(raw, message: message, today: today)
    }

    /// The model's answer before the checks. A failed call is tried once more after a short pause,
    /// because the on-device model sometimes fails briefly when the Mac is short of memory.
    public static func readRaw(_ message: String, today: Date = .now) async throws -> RawRead {
        do {
            return try await attempt(message, today: today)
        } catch let e as LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize, .guardrailViolation, .unsupportedLanguageOrLocale: throw e
            default: break
            }
        } catch {}
        try await Task.sleep(for: .milliseconds(700))
        return try await attempt(message, today: today)
    }

    private static func attempt(_ message: String, today: Date) async throws -> RawRead {
        let cleaned = MessageText.clean(message)
        let ref = MessageText.referenceDay(stamp: cleaned.lastStamp, today: today)
        let session = LanguageModelSession(instructions: instructions(today: ref))
        let response = try await session.respond(
            to: "Message:\n\(cleaned.text)",
            generating: RawRead.self,
            options: GenerationOptions(samplingMode: .greedy))
        return response.content
    }

    public static func prewarm() {
        LanguageModelSession(instructions: instructions(today: .now)).prewarm()
    }

    static func instructions(today: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, d MMMM yyyy"
        return """
        Today is \(f.string(from: today)).
        You read work messages copied from WhatsApp and list the meetings in them.
        First decide the messageType:
        - invite: the message sets up a meeting, call or review at a date and time.
        - reschedule: an existing meeting is postponed, preponed, moved or given a new date or time.
        - cancellation: a meeting is cancelled or called off.
        - other: greetings, thanks, chat, reminders to send files, travel updates. Return no meetings.
        Then list each meeting once. Agenda points, discussion items and time slots inside one meeting \
        belong in that meeting's agenda, not in separate meetings. Different meetings have different \
        subjects or different dates.
        Copy text exactly as written in the message: dates like "Wednesday, December 30" or "25/12/2026" or \
        "tomorrow", times like "3.30pm" or "1530 hrs". Do not convert or calculate dates or times.
        For a reschedule, dateText and startText are the NEW slot, oldDateText and oldStartText the earlier one.
        For a cancellation, dateText and startText are the cancelled meeting's slot.
        The title is the subject of the meeting, for example "Review of data policy draft". Never use a date \
        or "Meeting" alone as the title.
        Leave a field empty when the message does not give it. Never invent details.
        """
    }
}

extension InviteReader {
    /// A model error in plain words.
    public static func describe(_ error: Error) -> String {
        if let e = error as? LanguageModelSession.GenerationError {
            switch e {
            case .exceededContextWindowSize:
                return "The message is too long for the on-device model. Paste only the part with the invite."
            case .guardrailViolation:
                return "The on-device model declined to read this message. Fill in the details by hand."
            case .assetsUnavailable:
                return "The on-device model is not ready. Try again in a few minutes."
            case .decodingFailure:
                return "The model's answer could not be read. Try again."
            default:
                return "Could not read the message: \(e.localizedDescription)"
            }
        }
        return "Could not read the message: \(error.localizedDescription)"
    }
}
