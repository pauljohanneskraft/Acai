import Foundation
import Testing
@testable import AcaiMCP

@Suite("Tree Event Log", .timeLimit(.minutes(1)))
struct TreeEventLogTests {
    private let log = TreeEventLog(markerDirectory: "/tmp/markers")

    @Test func aMarkerWithoutAnEarlierChangeMeansNoChange() {
        let marker = log.nextMarker()
        log.record(["/tmp/markers", "/tmp/markers/\(marker)"])
        #expect(!log.hasChange(before: marker, timeout: 20))
        #expect(!log.hasRecordedChange)
    }

    @Test(arguments: ["/project/A.swift", "/tmp/markers-of-another-tool/1", "/"])
    func anyOtherPathIsAChange(path: String) {
        let marker = log.nextMarker()
        log.record([path, "/tmp/markers/\(marker)"])
        #expect(log.hasChange(before: marker, timeout: 20))
        #expect(log.hasRecordedChange)
    }

    @Test func aMissingMarkerCountsAsAChange() {
        #expect(log.hasChange(before: log.nextMarker(), timeout: 0.01))
        #expect(!log.hasRecordedChange)
    }

    /// Creating and deleting a marker cause an event each.
    @Test func aLateEventOfAnEarlierMarkerDoesNotAnswerForTheNext() {
        let first = log.nextMarker()
        log.record(["/tmp/markers/\(first)"])
        let second = log.nextMarker()
        log.record(["/tmp/markers/\(first)"])
        #expect(log.hasChange(before: second, timeout: 0.01))
    }

    @Test func aCheckWaitsForEventsThatArriveLater() async {
        let marker = log.nextMarker()
        Thread.detachNewThread { [log] in
            Thread.sleep(forTimeInterval: 0.05)
            log.record(["/tmp/markers/\(marker)"])
        }
        #expect(!log.hasChange(before: marker, timeout: 20))
    }
}
