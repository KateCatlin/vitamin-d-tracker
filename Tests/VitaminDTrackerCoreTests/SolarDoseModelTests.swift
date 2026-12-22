import Foundation
import Testing
@testable import VitaminDTrackerCore

struct SolarDoseModelTests {
    private let location = HomeLocation(cityName: "Reference", latitude: 0, longitude: 0)
    private var noon: Date { Date(timeIntervalSince1970: 1_774_094_400) }

    private func session(start: Date, minutes: Double, fraction: Double = 0.25,
                         uv: Double = 7, cloud: Double = 0,
                         uvReference: Date? = nil) -> SunExposureSession {
        SunExposureSession(location: location, startTime: start,
            endTime: start.addingTimeInterval(minutes * 60), skinExposureFraction: fraction,
            cloudCoverFraction: cloud, estimatedUVIndex: uv, isCompleted: true,
            calculation: SunExposureCalculation(timeZoneIdentifier: "GMT", samples: [
                SolarExposureSample(date: start, uvIndex: uv, source: .weatherAdjusted,
                    skinFraction: fraction, cloudFraction: cloud, skinType: .typeII,
                    uvReferenceDate: uvReference)
            ]))
    }

    @Test func spectralReferenceAnchorsAndNight() {
        #expect(abs(SolarDoseModel.spectralRatio(solarElevation: 68.4) - 2) < 1e-9)
        #expect(abs(SolarDoseModel.spectralRatio(solarElevation: 21.5) - 1.2) < 1e-9)
        #expect(SolarDoseModel.spectralRatio(solarElevation: -1) == 0)
    }

    @Test func cloudCorrectionExactlyOnce() {
        var sample = SolarExposureSample(date: noon, uvIndex: 7, source: .weatherAdjusted,
                                        skinFraction: 0.25, cloudFraction: 1)
        #expect(SolarDoseModel.effectiveUV(sample) == 7)
        sample.source = .clearSkyModel
        #expect(SolarDoseModel.effectiveUV(sample) == 1.75)
        sample.uvIndex = .nan
        #expect(SolarDoseModel.effectiveUV(sample) == 0)
    }

    @Test func smallDoseSlopeHasNoArtificialBoost() {
        let minutes = 0.00001
        let input = SunExposureCalculator.estimateVitaminDGain(uvIndex: 7, skinExposureFraction: 0.25,
            cloudCoverFraction: 0, durationMinutes: minutes, skinType: .typeII)
        let expected = 7 * 0.015 * 2 * 0.25 * SolarDoseModel.wholeBodyIUPerSDD * minutes
            * SolarDoseModel.serumInputPerIU
        #expect(abs(input / expected - 1) < 0.00001)
    }

    @Test func timerRestartsDoNotResetDailySaturation() throws {
        let whole = session(start: noon, minutes: 60)
        // All pieces share one weather reading (fetched at noon), so only the
        // timer restarts differ from the whole session, not the UV input.
        let split = (0..<6).map { session(start: noon.addingTimeInterval(Double($0) * 600), minutes: 10,
                                          uvReference: noon) }
        let date = noon.addingTimeInterval(3600)
        let wholeIU = try #require(SolarDoseModel.recalculate([whole], through: date).first?.calculation?.equivalentIU)
        let splitIU = SolarDoseModel.recalculate(split, through: date).reduce(0) { $0 + $1.estimatedEquivalentIU }
        #expect(abs(splitIU - wholeIU) / wholeIU < 0.001)
    }

    @Test func sliderChangeDoesNotRewriteEarlierExposure() throws {
        var changed = session(start: noon, minutes: 20, fraction: 0.25)
        changed.calculation?.samples.append(SolarExposureSample(date: noon.addingTimeInterval(600),
            uvIndex: 7, source: .weatherAdjusted, skinFraction: 0.5, cloudFraction: 0, skinType: .typeII))
        let end = noon.addingTimeInterval(1200)
        let result = try #require(SolarDoseModel.recalculate([changed], through: end).first)
        let low = try #require(SolarDoseModel.recalculate([session(start: noon, minutes: 20)], through: end).first)
        let high = try #require(SolarDoseModel.recalculate([session(start: noon, minutes: 20, fraction: 0.5)], through: end).first)
        #expect(result.estimatedEquivalentIU > low.estimatedEquivalentIU)
        #expect(result.estimatedEquivalentIU < high.estimatedEquivalentIU)
    }

    @Test func noProductionAtNightAndNoInvalidGains() {
        let night = noon.addingTimeInterval(12 * 3600)
        let result = SolarDoseModel.recalculate([session(start: night, minutes: 10)], through: night.addingTimeInterval(600))
        #expect(result[0].estimatedEquivalentIU == 0)
        #expect(SunExposureCalculator.estimateVitaminDGain(uvIndex: .infinity, skinExposureFraction: 0.25,
            cloudCoverFraction: 0, durationMinutes: 10) == 0)
    }

    @Test func releaseConservesInputAndIsDelayed() {
        #expect(SolarDoseModel.releasedFraction(daysAfterExposure: 0) == 0)
        let total = (1...365).reduce(0.0) { $0 + SolarDoseModel.releasedFraction(daysAfterExposure: $1) }
        #expect(abs(total - 1) < 1e-12)
        #expect(SolarDoseModel.serumInputPerIU == ModelingAssumptions.dailySupplementRise(doseIU: 1, vitaminDType: .d3))
    }

    @Test func loggedSunIsAdditiveToTheBackground() throws {
        // The background baseline covers routine incidental sun; a logged
        // session is extra and must reach the blood even with a home location.
        let completed = SolarDoseModel.recalculate([session(start: noon, minutes: 10)],
                                                   through: noon.addingTimeInterval(600))
        let input = try #require(completed.first?.calculation?.serumInput)
        let home = HomeLocation(cityName: "Reference", latitude: 0, longitude: 0)
        let anchorDate = noon
        let with = VitaminDModel.computeCurrentLevel(anchorLevel: 25, anchorDate: anchorDate,
            currentDate: anchorDate.addingTimeInterval(400 * 86400), supplementPlans: [],
            sunSessions: completed, homeLocation: home)
        let without = VitaminDModel.computeCurrentLevel(anchorLevel: 25, anchorDate: anchorDate,
            currentDate: anchorDate.addingTimeInterval(400 * 86400), supplementPlans: [],
            sunSessions: [], homeLocation: home)
        let credited = with.events.reduce(0) { $0 + $1.sunExposureGain }
        #expect(abs(credited - input) / input < 0.001)
        #expect(with.events.reduce(0) { $0 + $1.sunExposureGain } > without.events.reduce(0) { $0 + $1.sunExposureGain })
    }

    @Test func catchUpKeepsPendingReleaseAndMatchesDailyUpdates() throws {
        let exposure = session(start: noon, minutes: 30)
        let completed = SolarDoseModel.recalculate([exposure], through: noon.addingTimeInterval(1800))
        let anchor = VitaminDStateEstimate(estimatedLevel: 30, source: .labMeasurement, confidence: .high, date: noon)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let end = try #require(calendar.date(byAdding: .day, value: 30, to: noon))
        let once = DailyUpdateService.catchUp(lastEstimate: anchor, currentDate: end,
            supplementPlans: [], sunSessions: completed)
        var daily = anchor
        for day in 1...30 {
            let date = try #require(calendar.date(byAdding: .day, value: day, to: noon))
            daily = DailyUpdateService.catchUp(lastEstimate: daily, currentDate: date,
                supplementPlans: [], sunSessions: completed).newEstimate
        }
        #expect(abs(daily.estimatedLevel - once.newEstimate.estimatedLevel) < 1e-10)
        #expect(once.events[0].sunExposureGain > 0)
        #expect(once.events[10].sunExposureGain > 0)
        let sameDay = DailyUpdateService.catchUp(lastEstimate: anchor, currentDate: noon.addingTimeInterval(1800),
            supplementPlans: [], sunSessions: completed)
        #expect(sameDay.newEstimate.estimatedLevel == 30)
    }

    @Test func legacyDecodeAndHistoricalGainArePreserved() throws {
        var legacy = session(start: noon, minutes: 10)
        legacy.calculation = nil
        legacy.estimatedVitaminDGain = 0.111209
        let data = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(SunExposureSession.self, from: data)
        #expect(decoded.calculation == nil)
        let recalculated = SolarDoseModel.recalculate([decoded], through: noon.addingTimeInterval(600))
        #expect(recalculated[0].estimatedVitaminDGain == legacy.estimatedVitaminDGain)
        #expect(abs(recalculated[0].estimatedEquivalentIU - 133.4508) < 0.001)
    }

    @Test func referenceExposureHasPhysicalDoseAndPlausibleMagnitude() throws {
        let end = noon.addingTimeInterval(600)
        let result = try #require(SolarDoseModel.recalculate([session(start: noon, minutes: 10)], through: end).first?.calculation)
        // Independent physical conversion: 7 UVI * 25 mW/m² * 600s / 100 J/m².
        #expect(abs(result.erythemalDose - 1.05) < 0.01)
        // 1.05 SED = 0.42 MED (type II) on 25% skin. Published whole-body MED
        // yields of 10,000–25,000 IU give 0.42 × 0.25 × that = 1,050–2,625 IU.
        // Broad reference range, not a clinical prediction interval.
        #expect((1050...2625).contains(result.equivalentIU))
        #expect(result.serumInput < 1)
    }

    @Test func receiptDoesNotClaimAnImmediateBloodLevelRise() throws {
        let result = try #require(SolarDoseModel.recalculate([session(start: noon, minutes: 10)],
            through: noon.addingTimeInterval(600)).first)
        #expect(result.estimatedEquivalentIU > 0)
        #expect(try #require(result.calculation).serumInput > 0)
        #expect(result.estimatedVitaminDGain == 0)
        // Persistence retains both the accurate receipt and the pending input.
        let saved = try JSONDecoder().decode(SunExposureSession.self, from: JSONEncoder().encode(result))
        #expect(saved.estimatedVitaminDGain == 0)
        #expect(saved.calculation?.serumInput == result.calculation?.serumInput)
    }

    @Test func zeroWeatherUVStaysZeroInDaylight() {
        let result = SolarDoseModel.recalculate([session(start: noon, minutes: 10, uv: 0)], through: noon.addingTimeInterval(600))
        #expect(result[0].estimatedEquivalentIU == 0)
        #expect(result[0].calculation?.erythemalDose == 0)
    }

    @Test func midnightSplitsProductionAndRoundTripsRawInputs() throws {
        var crossing = session(start: noon.addingTimeInterval(11 * 3600 + 55 * 60), minutes: 20)
        crossing.location.longitude = 180
        let end = try #require(crossing.endTime)
        let result = try #require(SolarDoseModel.recalculate([crossing], through: end).first)
        #expect(result.calculation?.dailyDoses.count == 2)
        let decoded = try JSONDecoder().decode(SunExposureSession.self, from: JSONEncoder().encode(result))
        #expect(decoded == result)
        #expect(decoded.calculation?.samples.first?.source == .weatherAdjusted)
        #expect(decoded.calculation?.version == 2)
    }

    @Test func repeatedEquivalentInputMatchesSupplementEquilibrium() {
        // A fixed 1000-IU/day input isolates the release kernel from UV calibration.
        let rate = ModelingAssumptions.dailyDecayRate
        var level = 0.0
        for day in 1...365 {
            let releasedIU = (1...day).reduce(0.0) { $0 + 1000 * SolarDoseModel.releasedFraction(daysAfterExposure: $1) }
            level = level * (1 - rate) + releasedIU * SolarDoseModel.serumInputPerIU
        }
        #expect(abs(level - 10) < 0.001)
    }

    @Test func labAnchorDoesNotLosePendingRelease() throws {
        let completed = SolarDoseModel.recalculate([session(start: noon, minutes: 30)], through: noon.addingTimeInterval(1800))
        let labDay = noon.addingTimeInterval(3 * 86400)
        let lab = VitaminDTestResult(value: 35, unit: .ngPerML, testDate: labDay)
        let result = DailyUpdateService.applyLabResult(testResult: lab, currentDate: labDay.addingTimeInterval(86400),
            supplementPlans: [], sunSessions: completed)
        #expect(try #require(result.events.first).sunExposureGain > 0)
    }
}
