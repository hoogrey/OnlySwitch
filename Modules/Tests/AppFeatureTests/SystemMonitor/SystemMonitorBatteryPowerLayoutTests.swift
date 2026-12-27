import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct SystemMonitorBatteryPowerLayoutTests {
    @Test func compressesTheScreenshotGapWithoutLosingPoints() {
        let seconds = [0.0, 1, 2, 152, 153, 154]
        let points = seconds.enumerated().map { index, second in
            SystemMonitorBatteryPowerPoint(
                timestamp: Date(timeIntervalSince1970: second),
                watts: Double(index + 1), segment: index < 3 ? 0 : 1
            )
        }
        let layout = SystemMonitorBatteryPowerLayout.make(points: points, plotWidth: 232)
        #expect(layout.xPositions == [0, 55, 110, 122, 177, 232])
        #expect(layout.gaps == [110.0...122.0])
        #expect(layout.segments == [0..<3, 3..<6])
    }

    @Test func emptyAndSinglePoint() {
        let empty = SystemMonitorBatteryPowerLayout.make(points: [], plotWidth: 100)
        #expect(empty.xPositions == [])
        #expect(empty.gaps == [])
        let single = SystemMonitorBatteryPowerLayout.make(points: points([4], [0]), plotWidth: 100)
        #expect(single.xPositions == [50])
        #expect(single.gaps == [])
        #expect(empty.segments == [])
        #expect(single.segments == [0..<1])
    }

    @Test func preservesElapsedTimeWithinAContinuousSegment() {
        let layout = SystemMonitorBatteryPowerLayout.make(points: points([0, 1, 4], [0, 0, 0]), plotWidth: 100)
        #expect(layout.xPositions == [0, 25, 100])
        #expect(layout.gaps.isEmpty)
    }

    @Test func separateSegmentsShareTheSameElapsedTimeScale() {
        let input = points([0, 1, 4, 157, 159], [0, 0, 0, 1, 1])
        let layout = SystemMonitorBatteryPowerLayout.make(points: input, plotWidth: 132)
        #expect(layout.xPositions == [0, 20, 80, 92, 132])
        #expect(layout.gaps == [80.0...92.0])
    }

    @Test func mixedSingletonAndContinuousSegmentsKeepEveryPoint() {
        let layout = SystemMonitorBatteryPowerLayout.make(
            points: points([0, 1, 20, 40, 41], [0, 0, 1, 2, 2]), plotWidth: 100
        )
        #expect(layout.xPositions == [0, 40, 50, 60, 100])
        #expect(layout.gaps == [40.0...50.0, 50.0...60.0])
    }

    @Test func singletonSegmentsFollowInputOrderEvenWhenTimeRepeatsOrGoesBackward() {
        let layout = SystemMonitorBatteryPowerLayout.make(points: points([10, 10, 9, 8], [0, 1, 2, 3]), plotWidth: 90)
        #expect(layout.xPositions == [0, 30, 60, 90])
        #expect(layout.gaps.count == 3)
        for (index, gap) in layout.gaps.enumerated() {
            #expect(abs((gap.lowerBound + gap.upperBound) / 2 - (15 + Double(index) * 30)) < 0.000001)
        }
    }

    @Test(arguments: [0.0, 1, 40, 232])
    func sixtySegmentsRemainBoundedAtNarrowWidths(width: Double) {
        let input = points((0..<60).map(Double.init), Array(0..<60))
        let layout = SystemMonitorBatteryPowerLayout.make(points: input, plotWidth: width)
        #expect(layout.xPositions.count == 60)
        #expect(layout.gaps.count == 59)
        #expect(layout.xPositions.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= width })
        #expect(zip(layout.xPositions, layout.xPositions.dropFirst()).allSatisfy { pair in pair.0 <= pair.1 })
        #expect(layout.gaps.allSatisfy { $0.lowerBound.isFinite && $0.upperBound.isFinite && $0.lowerBound >= 0 && $0.upperBound <= width && $0.upperBound - $0.lowerBound <= 12 })
        #expect(layout.gaps.reduce(0.0) { $0 + $1.upperBound - $1.lowerBound } <= width * 0.2 + 0.000001)
    }

    @Test(arguments: [0.0, 1, 40, 232])
    func mixedSegmentsRespectTheGapBudget(width: Double) {
        let input = points([0, 1, 2, 50, 51, 52], [0, 0, 0, 1, 1, 1])
        let layout = SystemMonitorBatteryPowerLayout.make(points: input, plotWidth: width)
        #expect(layout.xPositions.count == input.count)
        #expect(layout.xPositions.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= width })
        #expect(zip(layout.xPositions, layout.xPositions.dropFirst()).allSatisfy { pair in pair.0 <= pair.1 })
        #expect(layout.gaps.count == 1)
        #expect(layout.gaps.allSatisfy { $0.upperBound - $0.lowerBound <= min(12, width * 0.2) + 0.000001 })
    }

    @Test func nonfiniteWidthsCollapseToZero() {
        for width in [Double.nan, .infinity, -.infinity, -1] {
            let layout = SystemMonitorBatteryPowerLayout.make(points: points([0, 1, 10], [0, 0, 1]), plotWidth: width)
            #expect(layout.xPositions == [0, 0, 0])
            #expect(layout.gaps.allSatisfy { $0 == 0...0 })
        }
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func actualSegmentsRemainBoundedWithInvalidAndBackwardTimes(invalid: Double) {
        let seconds = [0.0, 1, 3, invalid, 4, 3, 5]
        let history = SystemMonitorHistory(snapshots: seconds.map { snapshot($0, watts: 1) })
        let input = SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        #expect(input.map(\.segment) == [0, 0, 0, 1, 2, 3, 3])
        let layout = SystemMonitorBatteryPowerLayout.make(points: input, plotWidth: 232)
        #expect(layout.xPositions.count == seconds.count)
        #expect(layout.gaps.count == 3)
        #expect(layout.xPositions.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 232 })
        #expect(zip(layout.xPositions, layout.xPositions.dropFirst()).allSatisfy { $0.0 <= $0.1 })
        #expect(layout.gaps.allSatisfy { $0.lowerBound >= 0 && $0.upperBound <= 232 })
    }

    @Test func currentPointRequiresAValidLastSnapshotEvenAtTheSameTimestamp() {
        let valid = snapshot(10, watts: 5)
        for missing in [Double?.none, .some(.nan), .some(.infinity), .some(-.infinity)] {
            let history = SystemMonitorHistory(snapshots: [valid, snapshot(10, watts: missing)])
            #expect(currentPowerPointIndex(history) == nil)
        }
        #expect(currentPowerPointIndex(SystemMonitorHistory()) == nil)
        let history = SystemMonitorHistory(snapshots: [valid, snapshot(11, watts: nil), snapshot(12, watts: -2)])
        #expect(currentPowerPointIndex(history) == 1)
    }

    private func currentPowerPointIndex(_ history: SystemMonitorHistory) -> Int? {
        SystemMonitorBatteryHealthPresentation.currentPowerPointIndex(
            history: history, points: SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        )
    }

    private func points(_ seconds: [Double], _ segments: [Int]) -> [SystemMonitorBatteryPowerPoint] {
        zip(seconds, segments).enumerated().map { index, pair in
            SystemMonitorBatteryPowerPoint(timestamp: Date(timeIntervalSince1970: pair.0),
                                           watts: Double(index), segment: pair.1)
        }
    }

    private func snapshot(_ second: Double, watts: Double?) -> SystemMonitorSnapshot {
        SystemMonitorSnapshot(timestamp: Date(timeIntervalSince1970: second), battery: .available(
            SystemMonitorBattery(charge: 0.8, state: .charging, health: .init(netPowerWatts: watts))
        ))
    }
}
