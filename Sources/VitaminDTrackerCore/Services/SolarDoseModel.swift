import Foundation

/// Versioned raw inputs. Weather-adjusted UV must never receive a second cloud correction.
public enum SolarUVSource: String, Codable, Sendable {
    case weatherAdjusted
    case clearSkyModel
}

public struct SolarExposureSample: Codable, Equatable, Sendable {
    public var date: Date
    public var uvIndex: Double
    public var source: SolarUVSource
    public var skinFraction: Double
    public var cloudFraction: Double
    public var skinType: FitzpatrickSkinType?
    public var uvReferenceDate: Date?

    public init(date: Date, uvIndex: Double, source: SolarUVSource, skinFraction: Double,
                cloudFraction: Double, skinType: FitzpatrickSkinType? = nil,
                uvReferenceDate: Date? = nil) {
        self.date = date
        self.uvIndex = uvIndex
        self.source = source
        self.skinFraction = skinFraction
        self.cloudFraction = cloudFraction
        self.skinType = skinType
        self.uvReferenceDate = uvReferenceDate
    }
}

public struct SolarDailyDose: Codable, Equatable, Sendable {
    public var date: Date
    public var equivalentIU: Double
}

public struct SunExposureCalculation: Codable, Equatable, Sendable {
    public var version: Int = SolarDoseModel.version
    public var timeZoneIdentifier: String
    public var samples: [SolarExposureSample]
    public var erythemalDose: Double = 0
    public var vitaminDWeightedDose: Double = 0
    public var equivalentIU: Double = 0
    /// Total eventual input into the serum compartment, not an instantaneous increase.
    public var serumInput: Double = 0
    public var dailyDoses: [SolarDailyDose] = []

    public init(timeZoneIdentifier: String = TimeZone.current.identifier,
                samples: [SolarExposureSample] = []) {
        self.timeZoneIdentifier = timeZoneIdentifier
        self.samples = samples
    }

    /// Books the session to the civil days of where the sun is, not where the
    /// phone's clock is set (e.g. a Sydney session on a Seattle phone).
    public init(location: HomeLocation, samples: [SolarExposureSample] = []) {
        self.init(timeZoneIdentifier: location.timeZone.identifier, samples: samples)
    }
}

/// A provisional, auditable dose model, not a clinically validated individual predictor.
/// CIE 209:2014 supplies the physical units and reference equivalences. See MODELING.md.
public enum SolarDoseModel {
    public static let version = 2

    /// Oral-equivalent IU per SDD of horizontal (UV-index) dose over the whole body,
    /// before saturation. Calibrated to the published rule of thumb that 1/4 MED on
    /// 1/4 of the body (type II, high summer sun) makes ~1,000 IU, i.e. a linear
    /// ~16,000 IU per whole-body MED (published range ~10,000–25,000 IU).
    /// 1/4 MED = 0.625 SED = 1.25 SDD at high sun → 1,000 / (0.25 × 1.25) = 3,200.
    /// Already reflects real body geometry, so no separate geometry factor applies.
    public static let wholeBodyIUPerSDD = 3200.0

    /// Characteristic saturation dose: 7.5 SDD ≈ 1.5 MED for type II at high sun.
    /// Chosen so the daily whole-body ceiling (wholeBodyIUPerSDD × saturationSDD
    /// = 24,000 IU) sits at the top of the published whole-body MED range, and
    /// 1 MED whole-body still yields ~11,700 IU after saturation.
    public static let saturationSDD = 7.5

    /// Ceiling for full-body exposure in one solar day, in oral-equivalent IU.
    public static var dailyWholeBodyCeilingIU: Double { wholeBodyIUPerSDD * saturationSDD }

    public static let releaseTimeDays = 7.0

    public static var serumInputPerIU: Double {
        ModelingAssumptions.dailySupplementRise(doseIU: 1, vitaminDType: .d3)
    }

    /// Linear interpolation of CIE's example spectra (SZA 21.6°: 2; 68.5°: 1.2;
    /// near the horizon: ~0.5). This is not an ozone-resolved radiative-transfer model.
    public static func spectralRatio(solarElevation: Double) -> Double {
        guard solarElevation.isFinite, solarElevation > 0 else { return 0 }
        if solarElevation >= 68.4 { return 2 }
        if solarElevation >= 21.5 {
            return 1.2 + (solarElevation - 21.5) / 46.9 * 0.8
        }
        return 0.5 + solarElevation / 21.5 * 0.7
    }

    /// Solar-only factors: interpolate the 1.3-fold II/VI inhibition from Young 2020.
    /// Intermediate types and unknown pigmentation remain modeling assumptions.
    public static func pigmentationFactor(_ type: FitzpatrickSkinType?) -> Double {
        guard let type else { return (1 + 1 / 1.3) / 2 }
        return 1 - Double(max(type.rawValue - 2, 0)) / 4 * (1 - 1 / 1.3)
    }

    public static func effectiveUV(_ sample: SolarExposureSample) -> Double {
        guard sample.uvIndex.isFinite, sample.cloudFraction.isFinite else { return 0 }
        let uv = max(sample.uvIndex, 0)
        return sample.source == .weatherAdjusted ? uv
            : uv * (1 - 0.75 * min(max(sample.cloudFraction, 0), 1))
    }

    public static func solarElevation(location: HomeLocation, date: Date) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let day = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
        let hour = Double(calendar.component(.hour, from: date))
            + Double(calendar.component(.minute, from: date)) / 60
            + Double(calendar.component(.second, from: date)) / 3600
        let declination = BaselineEstimator.solarDeclinationDegrees(dayOfYear: day) * .pi / 180
        let latitude = location.latitude * .pi / 180
        let angle = (15 * (hour - 12) + location.longitude) * .pi / 180
        let sine = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(angle)
        return asin(min(max(sine, -1), 1)) * 180 / .pi
    }

    /// Rebuild only v2 calculations. Daily saturation is shared across all sessions.
    /// Samples are piecewise constant; minute integration handles sun angle and midnight.
    public static func recalculate(_ sessions: [SunExposureSession], through now: Date) -> [SunExposureSession] {
        var result = sessions
        var cumulativeDose: [Date: Double] = [:]
        var cursors: [(index: Int, start: Date, end: Date, sample: SolarExposureSample)] = []
        for index in result.indices {
            guard var calculation = result[index].calculation, calculation.version == version else { continue }
            calculation.erythemalDose = 0
            calculation.vitaminDWeightedDose = 0
            calculation.equivalentIU = 0
            calculation.serumInput = 0
            calculation.dailyDoses = []
            result[index].calculation = calculation
            let end = min(result[index].endTime ?? now, now)
            let samples = calculation.samples.sorted { $0.date < $1.date }
            for (position, sample) in samples.enumerated() {
                let next = position + 1 < samples.count ? samples[position + 1].date : end
                let start = max(sample.date, result[index].startTime)
                if min(next, end) > start {
                    cursors.append((index, start, min(next, end), sample))
                }
            }
        }
        cursors.sort { $0.start < $1.start }
        for cursor in cursors {
            let session = result[cursor.index]
            guard var calculation = session.calculation else { continue }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: calculation.timeZoneIdentifier) ?? .current
            var start = cursor.start
            while start < cursor.end {
                let day = calendar.startOfDay(for: start)
                guard let midnight = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                let end = min(cursor.end, min(start.addingTimeInterval(60), midnight))
                let midpoint = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
                let elevation = solarElevation(location: session.location, date: midpoint)
                var sample = cursor.sample
                // Re-evaluate astronomical UV, including after sunset. For weather samples,
                // scale the measured weather attenuation with the changing clear-sky curve.
                let clearUV = BaselineEstimator.estimateUVIndex(location: session.location, date: midpoint)
                if sample.source == .clearSkyModel {
                    sample.uvIndex = clearUV
                } else {
                    let reference = BaselineEstimator.estimateUVIndex(location: session.location,
                                                                     date: sample.uvReferenceDate ?? sample.date)
                    if reference > 0 {
                        sample.uvIndex *= min(clearUV / reference, 2)
                    } else if elevation <= 0 {
                        sample.uvIndex = 0
                    }
                }
                let sed = effectiveUV(sample) * 0.015 * end.timeIntervalSince(start) / 60
                let fraction = sample.skinFraction.isFinite ? min(max(sample.skinFraction, 0), 1) : 0
                let sdd = fraction > 0 ? sed * spectralRatio(solarElevation: elevation) * pigmentationFactor(sample.skinType) : 0
                let previous = cumulativeDose[day, default: 0]
                // Normalized dose saturation: its derivative at zero is 1, never 1.5.
                let useful = saturationSDD * exp(-previous / saturationSDD) * (-expm1(-sdd / saturationSDD))
                cumulativeDose[day] = previous + sdd
                let iu = useful * fraction * wholeBodyIUPerSDD
                calculation.erythemalDose += sed
                calculation.vitaminDWeightedDose += sdd * fraction
                calculation.equivalentIU += iu
                if let last = calculation.dailyDoses.indices.last, calculation.dailyDoses[last].date == day {
                    calculation.dailyDoses[last].equivalentIU += iu
                } else {
                    calculation.dailyDoses.append(SolarDailyDose(date: day, equivalentIU: iu))
                }
                start = end
            }
            calculation.serumInput = calculation.equivalentIU * serumInputPerIU
            result[cursor.index].calculation = calculation
            // estimatedVitaminDGain is the *immediate* credit used by legacy
            // sessions. V2 input arrives over later days, so it stays zero here;
            // displays read SunExposureSession.estimatedSerumInput instead.
            result[cursor.index].estimatedVitaminDGain = 0
        }
        return result
    }

    /// Unit-mass release kernel. Delay is provisional; it conserves the same total input
    /// per equivalent IU as oral D3. No full session gain is added immediately.
    public static func releasedFraction(daysAfterExposure: Int) -> Double {
        guard daysAfterExposure >= 1 else { return 0 }
        let rate = 1 - exp(-1 / releaseTimeDays)
        return rate * exp(-Double(daysAfterExposure - 1) / releaseTimeDays)
    }
}
