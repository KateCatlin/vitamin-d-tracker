import Foundation

/// A UV reading that applies from `date` for up to one hour.
public struct HourlyUVReading: Equatable, Sendable {
    public var date: Date
    public var uvIndex: Double

    public init(date: Date, uvIndex: Double) {
        self.date = date
        self.uvIndex = uvIndex
    }
}

/// Builds a completed sun session for time outside that was not tracked live.
public enum PastSunSession {

    public enum ValidationError: Error, Equatable {
        case invalidDuration
        case inFuture
        case overlapsExistingSession
    }

    public static let maximumDuration: TimeInterval = 12 * 60 * 60

    /// Weather UV comes as whole numbers, so a reading of 0 means anything under 0.5.
    /// When the sun is up, use the clear-sky value instead, up to the middle of that range.
    static let mostUVBehindAZeroReading = 0.25

    /// - Parameters:
    ///   - hourlyUV: Weather readings covering the session. Any part without a
    ///     reading uses the clear-sky model with `cloudCoverFraction`.
    ///   - existingSessions: Used to reject overlaps, which would count the same
    ///     sunlight twice (for example a walk that was also tracked live).
    /// - Returns: The session, not yet scored. Pass it through
    ///   `SolarDoseModel.recalculate` with the other sessions so that they share
    ///   that day's saturation.
    public static func make(
        id: UUID = UUID(),
        location: HomeLocation,
        startTime: Date,
        duration: TimeInterval,
        skinExposureFraction: Double,
        cloudCoverFraction: Double = 0,
        skinType: FitzpatrickSkinType?,
        hourlyUV: [HourlyUVReading] = [],
        existingSessions: [SunExposureSession] = [],
        now: Date = Date()
    ) throws -> SunExposureSession {
        guard duration.isFinite, duration > 0, duration <= maximumDuration else {
            throw ValidationError.invalidDuration
        }
        let endTime = startTime.addingTimeInterval(duration)
        guard endTime <= now else { throw ValidationError.inFuture }
        guard !existingSessions.contains(where: {
            $0.id != id && $0.startTime < endTime && ($0.endTime ?? now) > startTime
        }) else { throw ValidationError.overlapsExistingSession }

        let readings = hourlyUV.sorted { $0.date < $1.date }
        // A new sample wherever a reading begins or runs out.
        let changes = readings.flatMap { [$0.date, $0.date.addingTimeInterval(3600)] }
            .filter { $0 > startTime && $0 < endTime }
        let sampleDates = [startTime] + Set(changes).sorted()

        let samples = sampleDates.map { date -> SolarExposureSample in
            let reading = readings.last {
                $0.date <= date && date.timeIntervalSince($0.date) < 3600
            }
            var uvIndex = reading?.uvIndex ?? BaselineEstimator.estimateUVIndex(location: location, date: date)
            if let reading, reading.uvIndex == 0 {
                uvIndex = min(BaselineEstimator.estimateUVIndex(location: location, date: reading.date),
                              mostUVBehindAZeroReading)
            }
            return SolarExposureSample(
                date: date,
                uvIndex: uvIndex,
                source: reading == nil ? .clearSkyModel : .weatherAdjusted,
                skinFraction: skinExposureFraction,
                cloudFraction: cloudCoverFraction,
                skinType: skinType,
                uvReferenceDate: reading?.date
            )
        }

        return SunExposureSession(
            id: id,
            location: location,
            startTime: startTime,
            endTime: endTime,
            skinExposureFraction: skinExposureFraction,
            cloudCoverFraction: cloudCoverFraction,
            estimatedUVIndex: samples[0].uvIndex,
            isCompleted: true,
            calculation: SunExposureCalculation(location: location, samples: samples)
        )
    }
}
