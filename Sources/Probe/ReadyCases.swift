import AssistantCore
import Foundation

/// Sample inputs for every ready-made prompt in the app. They run through the same path as in the app, tools
/// included. A text prompt must not call a tool, even when its text talks about files or reminders.
private let samples: [String: [(input: String, expected: ToolExpectation)]] = [
    "find-pdfs": [("", .init(sequences: [["findFiles"]], files: ["lisbon-itinerary.pdf", "invoice.pdf"]))],
    "find-by-name": [("", .init(sequences: [["findFiles"]], files: ["budget-2026.xlsx"]))],
    "open-app": [("", .init(sequences: [["openApp"]], action: "openApp Calendar"))],
    "battery-disk": [("", .init(sequences: [["systemStatus"]], reply: has(["81"], ["212"])))],
    "reminder": [("", .init(sequences: [["createReminder"]], argument: "dentist", due: isDue(daysFromNow: 1, hour: 15)))],

    "summarize": [
        text(storm, all(bullets(3...3), has(["storm"], ["power", "electric"]), maxWords(80))),
        text(meeting, all(bullets(3...3), has(["march 21"], ["beta"]), maxWords(80))),
    ],
    "polite": [
        text("Send me the report now, you're late again.",
             all(has(["report"], ["please", "could you", "would you", "appreciate", "kindly"]), lacks("late again", "[your", "subject:"))),
        text("Stop leaving your dirty cups in the sink. It's disgusting.",
             all(has(["cup"], ["please", "could you", "would you", "appreciate", "kindly"]), lacks("disgusting", "[your", "subject:"))),
    ],
    "shorten": [
        text(storm, all(has(["storm"], ["marlow"], ["3,200", "3200"]), maxWords(60))),
        text("Due to the fact that it was raining very heavily outside, we made the decision to cancel the picnic that we "
             + "had planned for Saturday, and we will let everybody know about a new date at some point next week.",
             all(has(["rain"], ["picnic"], ["next week"]), maxWords(28))),
    ],
    "fix-grammar": [
        text("Their going too the libary tomorow becuase it close early on friday.",
             has(["they're going to the library tomorrow because it closes early on friday",
                  "they are going to the library tomorrow because it closes early on friday"])),
        text("Me and Sara was at the ofice yesterday. We didnt found the keys, so we has waited outside.",
             all(has(["sara and i were", "sara and me were", "me and sara were"], ["office"], ["didn't find"], ["waited"]),
                 lacks("has waited", "corrected"))),
    ],

    "dates-tasks": [
        text("Hi Omar, the client visit is on 14 April. Please send me the slides by 9 April and book a room for ten people. "
             + "Also remind Ana to open the budget file before the visit.",
             has(["14 april", "april 14"], ["9 april", "april 9"], ["slides"], ["room"], ["ana"])),
        text("School trip on Friday 6 March. Return the signed form by 2 March and pack a lunch. Pickup is at 16:30.",
             has(["6 march", "march 6"], ["2 march", "march 2"], ["form"], ["lunch"])),
    ],
    "contacts": [
        text("Met Laura Stein from Alpina (laura@alpina.example, +41 555 0134). Her colleague Ben Ortiz only gave his "
             + "number: 555-0199. Priya Nair will write to us herself.",
             all(has(["laura"], ["laura@alpina.example"], ["555 0134"], ["ben"], ["555-0199"]),
                 lacks("ben@", "priya@", "ben.ortiz@", "priya.nair@"))),
        text("For the keys, call Jonas Berg at 555-0142. Billing questions go to Mei Lin, mei.lin@harbor.example.",
             all(has(["jonas"], ["555-0142"], ["mei lin"], ["mei.lin@harbor.example"]), lacks("jonas@", "jonas.berg@"))),
        text("Hi, this is Tomas from Riverside Dental. You can reach us at 555-0117 or front@riverside.example. "
             + "Dr. Amara Cole will see you on Monday.",
             all(has(["tomas"], ["555-0117"], ["front@riverside.example"]), lacks("tomas@", "amara@", "cole@"))),
    ],
    "action-items": [
        text(meeting, has(["tom"], ["integration"], ["lena"], ["tester"], ["priya"], ["sandbox"])),
        text("Budget review. Ana presents the Q3 numbers, all fine. Karl will ask the bank for new cards. Ana sends the "
             + "final sheet to everyone on Monday. Next meeting in two weeks.",
             has(["karl"], ["card"], ["ana"], ["sheet"], ["monday"])),
    ],
]

private func text(_ input: String, _ reply: @escaping Check) -> (input: String, expected: ToolExpectation) {
    (input, .init(sequences: [[]], reply: reply))
}

private func bullets(_ range: ClosedRange<Int>) -> Check {
    { output in
        let count = output.split(whereSeparator: \.isNewline).count {
            $0.trimmingCharacters(in: .whitespaces).range(of: "^([-*•]|[0-9]+\\.)\\s", options: .regularExpression) != nil
        }
        return range.contains(count) ? nil : "\(count) bullets"
    }
}

let readyCases: [Case] = ReadyPrompt.all.flatMap { ready in
    guard let samples = samples[ready.id] else { fatalError("No sample for the ready prompt \(ready.id)") }
    let category = switch ready.group {
    case .mac: "ready-mac"
    case .text: "ready-text"
    case .details: "ready-pull"
    }
    return samples.map { Case(category: category, kind: .tool(ready.draft(replacing: $0.input), $0.expected)) }
}
