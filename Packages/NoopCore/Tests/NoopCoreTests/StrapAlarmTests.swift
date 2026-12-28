import Foundation
import Testing
@testable import NoopCore

@Suite("WHOOP 4.0 Firmware Alarms & Scheduler")
struct StrapAlarmTests {

    @Test("Whoop4Command.setAlarmTime encodes confirmed 9-byte cmd 66 frame")
    func alarmWireCommands() throws {
        let epoch: UInt32 = 0x6789_ABCD
        let setData = Whoop4Command.setAlarmTime(unix: epoch, seq: 4)
        let setFrame = try #require(Whoop4Frame.validateAndParse(setData))
        #expect(setFrame.packetType == 0x23)
        #expect(setFrame.seq == 4)
        #expect(setFrame.cmd == 66)
        #expect(Array(setFrame.payload) == [0x01, 0xCD, 0xAB, 0x89, 0x67, 0x00, 0x00, 0x00, 0x00])

        let disableFrame = try #require(Whoop4Frame.validateAndParse(Whoop4Command.disableAlarm(seq: 5)))
        #expect(disableFrame.cmd == 69)
        #expect(Array(disableFrame.payload) == [0x01])

        let getFrame = try #require(Whoop4Frame.validateAndParse(Whoop4Command.getAlarmTime(seq: 6)))
        #expect(getFrame.cmd == 67)
        #expect(Array(getFrame.payload) == [0x01])

        let runFrame = try #require(Whoop4Frame.validateAndParse(Whoop4Command.runAlarm(seq: 7)))
        #expect(runFrame.cmd == 68)
        #expect(Array(runFrame.payload) == [0x01])
    }

    @Test("Multiple alarms in one day roll cleanly to the next upcoming alarm")
    func multipleAlarmsSameDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Paris")!

        // Monday 2026-12-28 06:30
        let morning = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 6, minute: 30)))
        let a1 = StrapAlarm(hour: 7, minute: 0, label: "Réveil 1", weekdays: [], isEnabled: true)
        let a2 = StrapAlarm(hour: 7, minute: 10, label: "Réveil 2", weekdays: [], isEnabled: true)
        let a3 = StrapAlarm(hour: 14, minute: 0, label: "Sieste", weekdays: [.monday], isEnabled: true)

        // At 06:30 -> picks 07:00
        let first = try #require(StrapAlarmSchedule.nextScheduled(from: [a1, a2, a3], after: morning, calendar: cal))
        #expect(first.alarm.id == a1.id)
        #expect(cal.component(.hour, from: first.fireDate) == 7)
        #expect(cal.component(.minute, from: first.fireDate) == 0)

        // At 07:00:10 -> a1 (one-shot) auto-disables and scheduler immediately picks 07:10
        let afterFirst = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 7, minute: 0, second: 10)))
        let updated1 = StrapAlarmSchedule.disablingElapsedOneShot(
            in: [a1, a2, a3],
            armedAlarmId: first.alarm.id,
            armedFireDate: first.fireDate,
            now: afterFirst
        )
        #expect(updated1.first(where: { $0.id == a1.id })?.isEnabled == false)
        let second = try #require(StrapAlarmSchedule.nextScheduled(from: updated1, after: afterFirst, calendar: cal))
        #expect(second.alarm.id == a2.id)
        #expect(cal.component(.minute, from: second.fireDate) == 10)

        // At 07:10:10 -> a2 auto-disables and scheduler picks 14:00
        let afterSecond = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 7, minute: 10, second: 10)))
        let updated2 = StrapAlarmSchedule.disablingElapsedOneShot(
            in: updated1,
            armedAlarmId: second.alarm.id,
            armedFireDate: second.fireDate,
            now: afterSecond
        )
        let third = try #require(StrapAlarmSchedule.nextScheduled(from: updated2, after: afterSecond, calendar: cal))
        #expect(third.alarm.id == a3.id)
        #expect(cal.component(.hour, from: third.fireDate) == 14)
    }

    @Test("Repeating weekday alarm skips non-selected days")
    func weekdayRepetition() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Paris")!

        // Friday 2026-12-25 08:00
        let fridayAfter = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 8, minute: 0)))
        let weekdayAlarm = StrapAlarm(
            hour: 7,
            minute: 0,
            weekdays: [.monday, .tuesday, .wednesday, .thursday, .friday],
            isEnabled: true
        )
        let next = try #require(weekdayAlarm.nextFireDate(after: fridayAfter, calendar: cal))
        // Should jump over Sat 26 & Sun 27 to Monday 28 at 07:00
        #expect(cal.component(.day, from: next) == 28)
        #expect(cal.component(.hour, from: next) == 7)
        #expect(weekdayAlarm.repeatSummaryFR == "Lun – Ven")
    }

    @Test("CoachActionParser parses alarm, toggle_alarm, and delete_alarm tags")
    func coachAlarmActionsParsing() throws {
        let existing = StrapAlarm(hour: 7, minute: 0, label: "Semaine", weekdays: [.monday, .tuesday], isEnabled: false)
        let context = CoachActionContext(alarms: [existing])
        let reply = """
        Voici tes alarmes, à valider.
        <action>{"type":"alarm","time":"07:30","label":"Sport","weekdays":["lun","mer","ven"]}</action>
        <action>{"type":"toggle_alarm","item":"A1","enabled":true}</action>
        <action>{"type":"delete_alarm","item":"A1"}</action>
        """
        let parsed = CoachActionParser.split(reply, context: context)
        #expect(parsed.actions.count == 3)
        if case .addAlarm(let alarm) = parsed.actions[0] {
            #expect(alarm.hour == 7)
            #expect(alarm.minute == 30)
            #expect(alarm.label == "Sport")
            #expect(alarm.weekdays == [.monday, .wednesday, .friday])
            #expect(alarm.isEnabled == true)
        } else {
            Issue.record("Expected addAlarm")
        }
        if case .toggleAlarm(let alarm, let enabled) = parsed.actions[1] {
            #expect(alarm.id == existing.id)
            #expect(enabled == true)
        } else {
            Issue.record("Expected toggleAlarm")
        }
        if case .deleteAlarm(let alarm) = parsed.actions[2] {
            #expect(alarm.id == existing.id)
        } else {
            Issue.record("Expected deleteAlarm")
        }

        let stepReply = """
        Objectif prêt.
        <action>{"type":"step_goal","steps":10000}</action>
        <action>{"type":"step_goal","steps":null}</action>
        """
        let stepParsed = CoachActionParser.split(stepReply, context: context)
        #expect(stepParsed.actions == [.stepGoal(10_000), .stepGoal(nil)])
    }
}
