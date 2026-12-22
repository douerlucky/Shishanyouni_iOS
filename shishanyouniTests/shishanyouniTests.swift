//
//  shishanyouniTests.swift
//  shishanyouniTests
//
//  Created by douer_lucky on 2026/2/4.
//

import Testing
import Foundation
@testable import shishanyouni

struct shishanyouniTests {

    @Test func academicQuerySemesterChangesAtMidJanuaryAndMidAugust() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

        for (year, month, day, expectedYear, expectedTerm) in [
            (2027, 1, 14, 2026, 1),
            (2027, 1, 15, 2026, 2),
            (2027, 2, 1, 2026, 2),
            (2027, 8, 14, 2026, 2),
            (2027, 8, 15, 2027, 1),
            (2027, 8, 31, 2027, 1),
            (2027, 9, 1, 2027, 1),
        ] {
            let date = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
            let semester = AcademicPeriod.current(on: date, calendar: calendar)
            #expect(semester.year == expectedYear)
            #expect(semester.term == expectedTerm)
        }
    }

    @Test func parsesSchoolCalendarPageEntries() throws {
        let html = """
        var rc=[];
        rc.push({
            type: 'type0',
            bgdate: '2026-08-31',
            eddate: '2026-09-06',
            title:'开学周',
            bzinfo:'开学周不排课'
        });
        rc.push({
            type: 'type4',
            bgdate: '2026-10-23',
            eddate: '2026-10-24',
            title:'运动会禁排',
            bzinfo:'运动会禁排（禁排已控制）'
        });
        """

        let events = SchoolCalendarAPI.parseEmbeddedCalendarEvents(from: html)
        let openingWeek = try #require(events.first)
        let sportsMeet = try #require(events.last)

        #expect(events.count == 2)
        #expect(openingWeek.title == "开学周")
        #expect(openingWeek.description == "开学周不排课")
        #expect(openingWeek.type == .trimesterStart)
        #expect(openingWeek.endDate != nil)
        #expect(sportsMeet.title == "运动会禁排")
        #expect(sportsMeet.type == .activity)
    }

    @Test func firstLoginUsesRequestedHomepageDefaultsWithoutOverwritingCustomOrder() throws {
        let suiteName = "HomeLayerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let homeLayer = HomeLayer(defaults: defaults)
        #expect(homeLayer.preferredKeys == [.classroom, .physicalCalculator, .bus, .strategy, .club, .chargingStation])

        homeLayer.applyFirstLoginDefaultsIfNeeded(for: "2023307210124")
        #expect(homeLayer.preferredKeys == [.academic, .classroom, .nanhuRun, .bus, .strategy, .club, .chargingStation])

        // 已保存的排序属于用户选择；之后再次登录不能恢复默认项。
        homeLayer.remove(.bus)
        let restoredLayer = HomeLayer(defaults: defaults)
        restoredLayer.applyFirstLoginDefaultsIfNeeded(for: "2023307210124")
        #expect(restoredLayer.preferredKeys == [.academic, .classroom, .nanhuRun, .strategy, .club, .chargingStation])
    }

}
