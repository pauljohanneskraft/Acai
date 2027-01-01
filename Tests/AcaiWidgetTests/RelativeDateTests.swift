import Foundation
import SwiftUI
import Testing
@testable import AcaiWidget

@Suite("RelativeDate")
struct RelativeDateTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    @Test("An age stays an age across a day, month or year change", arguments: [
        DateComponents(year: 2026, month: 12, day: 30),
        DateComponents(year: 2027, month: 2, day: 1),
        DateComponents(year: 2027, month: 1, day: 1)
    ], ["en": "2 hours ago", "de": "vor 2 Stunden", "fr": "il y a 2 heures"])
    @available(iOS 18, *)
    func ageAcrossACalendarChange(midnight: DateComponents, expected: (language: String, age: String)) throws {
        let now = try #require(calendar.date(from: midnight)).addingTimeInterval(60)
        let format = RelativeDate(date: now.addingTimeInterval(-2 * 60 * 60 - 60)).format
            .calendar(calendar)
            .locale(Locale(identifier: expected.language))

        #expect(String(format.format(now).characters) == expected.age)
    }
}
