@testable import AssistantCore
import Foundation
import Testing

@Suite struct SidebarTests {
    private func conversation(_ prompt: String, _ reply: String = "", updated: Date = .now) -> Conversation {
        var conversation = Conversation()
        conversation.turns = [Turn(prompt: prompt)]
        conversation.turns[0].reply = reply
        conversation.updatedAt = updated
        return conversation
    }

    @Test func groupsByDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 0, minute: 10)))
        func age(_ day: Int, _ month: Int, _ hour: Int) throws -> ConversationAge {
            ConversationAge(of: try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))), now: now, calendar: calendar)
        }
        // The clocks went forward on 29 March, so that day has 23 hours.
        #expect(try age(30, 3, 0) == .today && age(29, 3, 0) == .yesterday && age(28, 3, 23) == .lastWeek)
        #expect(try age(23, 3, 0) == .lastWeek && age(22, 3, 23) == .older && age(31, 3, 9) == .today)

        let some = [conversation("a", updated: now), conversation("b", updated: now.addingTimeInterval(-60 * 86_400)), conversation("c", updated: now)]
        let groups = ConversationAge.grouped(some, now: now, calendar: calendar)
        #expect(groups.map(\.age) == [.today, .older] && groups[0].conversations.map(\.title) == ["a", "c"])
    }

    @Test func searchesTitlesPromptsAndReplies() {
        var some = conversation("Plan the garden", "Plant the blåbær first.")
        for search in ["", "  ", "GARDEN", "blabær", "plant"] { #expect(some.matches(search), "\(search)") }
        #expect(!some.matches("boat"))
        some.rename(to: "Summer")
        #expect(some.matches("summer") && some.matches("garden"))
    }

    @Test func renamesAndGoesBack() throws {
        var some = conversation("First line\nsecond")
        some.rename(to: "  My\nname ")
        #expect(some.title == "My name")
        #expect(try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(some)).title == "My name")
        some.rename(to: "a\u{202E}b\u{200B}c\u{7}")
        #expect(some.title == "abc")
        some.rename(to: "e" + String(repeating: "\u{301}", count: 50_000))
        #expect(try #require(some.customTitle).unicodeScalars.count <= 100)
        some.rename(to: " ")
        #expect(some.title == "First line" && some.customTitle == nil)
        some.rename(to: "First line")
        #expect(some.customTitle == nil)
    }

    @Test func readsConversationsFromEarlierVersions() throws {
        let old = #"{"id":"6F1C2B0E-7C1B-4E0B-9D53-0D5C1B0A7E11","createdAt":0,"updatedAt":0,"turns":[]}"#
        #expect(try JSONDecoder().decode(Conversation.self, from: Data(old.utf8)).customTitle == nil)
    }
}
