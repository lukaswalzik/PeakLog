import Foundation

enum CardioHeartRateCoverage {
    /// HealthKit samples are sorted by timestamp. Credit only their short coverage within active,
    /// unmeasured periods, without stretching sparse readings across a whole workout.
    static func zoneSeconds(
        in gaps: [DateInterval],
        from samples: [(date: Date, bpm: Int)],
        maxHR: Int
    ) -> [HeartRateZone: Int] {
        var seconds: [HeartRateZone: TimeInterval] = [:]
        var firstCandidate = 0
        for gap in gaps {
            while firstCandidate < samples.count,
                  samples[firstCandidate].date.addingTimeInterval(HeartRateReceiver.appleHealthTimeoutSeconds) <= gap.start {
                firstCandidate += 1
            }

            for index in firstCandidate..<samples.count {
                let sample = samples[index]
                guard sample.date < gap.end else { break }
                let start = max(sample.date, gap.start)
                var end = min(gap.end, sample.date.addingTimeInterval(HeartRateReceiver.appleHealthTimeoutSeconds))
                if index + 1 < samples.count {
                    end = min(end, samples[index + 1].date)
                }
                if end > start {
                    let zone = HeartRateZone.clampedZone(for: sample.bpm, maxHR: maxHR)
                    seconds[zone, default: 0] += end.timeIntervalSince(start)
                }
            }
        }
        return seconds.mapValues { Int($0) }
    }
}
