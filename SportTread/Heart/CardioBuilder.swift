import Foundation

/// The cardio builder: pick a heart-rate range and a length, and the workout is a short warm-up, one long main
/// part whose speed and incline the heart-rate hold keeps moving to hold the range, and a cool-down.
/// All pure, tested on every build.
enum CardioPlan {
    static let warmSeconds = 300
    static let coolSeconds = 240
    static let minMinutes = 15
    static let mainLabel = "Cardio"

    /// A heart-rate range to keep (inclusive).
    struct Target: Equatable {
        var low: Int
        var high: Int

        var mid: Int { (low + high) / 2 }
        /// The hold leaves things alone while the heart rate is within this many bpm of the middle (at least 3)
        var band: Double { max(3, Double(high - low) / 4) }

        /// "Push me": the aim starts a little above the bottom of the range and rises to a little under the top as the
        /// main part goes on (`progress` 0 to 1), so every workout asks a bit more of the heart. A narrow range stays put.
        func pushTarget(progress: Double) -> Int {
            guard high - low >= 8 else { return mid }
            let p = min(max(progress, 0), 1)
            return low + 3 + Int((Double(high - low - 6) * p).rounded())
        }

        /// Incline to add when the person slows down by `mph` by hand, to keep the effort: the heart-rate cost of the
        /// speed divided by the cost of a percent of incline (from the fitness test, else 6% per mph), in half percents.
        static func compensation(slowedBy mph: Double, model: FitnessModel?) -> Double {
            guard mph > 0.05 else { return 0 }
            var ratio = 6.0
            if let model, !model.isNoisy, model.perMph > 1, model.perIncline > 0.5 {
                ratio = min(max(model.perMph / model.perIncline, 2), 10)
            }
            return (mph * ratio * 2).rounded() / 2
        }
        var text: String { "\(low)–\(high) bpm" }
    }

    /// The range of a zone, in whole beats.
    static func target(zone: Int, zones: HeartZones) -> Target {
        let range = zones.range(zone)
        return Target(low: Int(range.lowerBound.rounded()), high: Int(range.upperBound.rounded()))
    }

    /// Where the main part starts: the speed (and incline) the fitness test says settles at the middle of the range,
    /// kept to walking speeds (the incline makes up the rest); without a good test the comfortable speed, flat.
    static func startingPoint(target: Int, model: FitnessModel?, limits: SpeedLimits, comfortable: Double,
                              allowJog: Bool = false) -> (mph: Double, incline: Double) {
        func tenth(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        func half(_ value: Double) -> Double { (value * 2).rounded() / 2 }
        let topSpeed = allowJog ? limits.jogHigh : limits.walkHigh
        let flat = min(max(comfortable, limits.walkLow), limits.walkHigh)
        guard let model, !model.isNoisy, model.perMph > 1 else { return (tenth(flat), 0) }
        let wanted = Double(target)
        let speed = (wanted - model.base) / model.perMph
        if speed < limits.walkLow { return (tenth(limits.walkLow), 0) }
        if speed <= topSpeed { return (tenth(speed), 0) }
        // Faster than walking speed would be needed: stay at the top walking speed and climb for the rest
        var incline = 0.0
        if model.perIncline > 0.5 {
            incline = (wanted - model.predict(mph: topSpeed, incline: 0)) / model.perIncline
        }
        incline = min(max(half(incline), 0), SafetyCheck.inclineCap(forMph: topSpeed), 6)
        return (tenth(topSpeed), incline)
    }

    /// Warm-up, the main part, cool-down. The main part's label has no "warm" or "cool" in it, so the hold works on it.
    static func workout(minutes: Int, target: Target, start: (mph: Double, incline: Double)) -> Workout {
        let total = max(minMinutes, minutes) * 60
        let main = total - warmSeconds - coolSeconds
        let warm = max(1.5, ((start.mph - 0.4) * 10).rounded() / 10)
        let steps = [
            WorkoutStep(label: "Warm-up", seconds: warmSeconds, mph: warm, incline: 0),
            WorkoutStep(label: "\(mainLabel), \(target.text)", seconds: main, mph: start.mph, incline: start.incline),
            WorkoutStep(label: "Cool-down", seconds: coolSeconds, mph: warm, incline: 0),
        ]
        return Workout(name: "Cardio \(target.text)",
                       summary: "Keeps your heart rate at \(target.text) by moving the speed and incline",
                       steps: steps)
    }

    /// How far the hold may go: walking speeds (jogging speeds when allowed), up to 10% incline (the speed cap still applies).
    static func holdLimits(limits: SpeedLimits, allowJog: Bool, maxIncline: Double) -> HeartRateHold.Limits {
        HeartRateHold.Limits(minMph: max(1.5, limits.walkLow),
                             maxMph: allowJog ? limits.jogHigh : limits.walkHigh,
                             maxIncline: min(10, maxIncline))
    }
}
