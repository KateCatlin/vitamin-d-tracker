import Foundation
import Testing
@testable import VitaminDTrackerCore

/// Sanity checks for the v2 solar vitamin D model against published ranges.
///
/// Every test passes explicit dates to `SolarDoseModel.recalculate(_:through:)`,
/// so the clock is simulated and nothing waits in real time.
///
/// Defaults: Fitzpatrick type II, 25% skin exposed, clear sky. The model has no
/// age input, so every result is already "age-neutral".
///
/// The IU ranges are sanity checks taken from published estimates
/// (whole-body 1 MED ≈ 10,000–25,000 IU, MED = 250 J/m² = 2.5 SED). They are
/// not exact truth. Do not loosen them just to make a test pass.
struct SunCalcAuditTests {

    // MARK: - Fixtures

    static let sydney = HomeLocation(cityName: "Sydney", country: "Australia",
                                     latitude: -33.8688, longitude: 151.2093)
    static let sydneyZone = "Australia/Sydney"
    static let seattleZone = "America/Los_Angeles"

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int,
                     zone: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day,
                                                  hour: hour, minute: minute))!
    }

    /// 4:54 PM Dec 22 2026 in Sydney = 9:54 PM Dec 21 2026 in Seattle.
    static let sydneyAfternoon = date(2026, 12, 22, 16, 54, zone: sydneyZone)
    /// 11:00 PM Dec 22 2026 in Sydney (dark).
    static let sydneyNight = date(2026, 12, 22, 23, 0, zone: sydneyZone)

    /// Runs one session through the time-resolved v2 path with a simulated clock.
    static func run(start: Date, minutes: Double, uv: Double = 3.5,
                    source: SolarUVSource = .weatherAdjusted,
                    fraction: Double = 0.25, cloud: Double = 0,
                    skinType: FitzpatrickSkinType? = .typeII,
                    timeZone: String = sydneyZone,
                    location: HomeLocation = sydney) -> SunExposureSession {
        let end = start.addingTimeInterval(minutes * 60)
        let session = SunExposureSession(
            location: location, startTime: start, endTime: end,
            skinExposureFraction: fraction, cloudCoverFraction: cloud,
            estimatedUVIndex: uv, isCompleted: true,
            calculation: SunExposureCalculation(timeZoneIdentifier: timeZone, samples: [
                SolarExposureSample(date: start, uvIndex: uv, source: source,
                                    skinFraction: fraction, cloudFraction: cloud,
                                    skinType: skinType, uvReferenceDate: start)
            ]))
        return SolarDoseModel.recalculate([session], through: end)[0]
    }

    /// Constant-UV path (no sun-angle drift). Its built-in spectral ratio is 2,
    /// the high-sun maximum, so this is the most generous the model can be.
    static func constantUVIU(uv: Double, minutes: Double, fraction: Double = 0.25,
                             cloud: Double = 0,
                             skinType: FitzpatrickSkinType? = .typeII) -> Double {
        SunExposureCalculator.estimateVitaminDGain(
            uvIndex: uv, skinExposureFraction: fraction, cloudCoverFraction: cloud,
            durationMinutes: minutes, skinType: skinType) / SolarDoseModel.serumInputPerIU
    }

    // MARK: - Diagnostics (Step 2: where does ~6,000 IU come from?)

    @Test func diagnoseImpliedWholeBodyMEDYield() {
        let elevation = SolarDoseModel.solarElevation(location: Self.sydney, date: Self.sydneyAfternoon)
        let ratio = SolarDoseModel.spectralRatio(solarElevation: elevation)
        let oneMinute = Self.run(start: Self.sydneyAfternoon, minutes: 1).estimatedEquivalentIU
        let medSED = 2.5
        let minutesToMED = medSED / (3.5 * ModelingAssumptions.sedPerMinutePerUVI)
        let linearWholeBody = oneMinute / 0.25 * minutesToMED
        let highSunLinear = medSED * 2 * SolarDoseModel.wholeBodyIUPerSDD
        let highSunSaturated = SolarDoseModel.saturationSDD * (1 - exp(-medSED * 2 / SolarDoseModel.saturationSDD))
            * SolarDoseModel.wholeBodyIUPerSDD
        let saturatedWholeBody = SolarDoseModel.saturationSDD * (1 - exp(-medSED * ratio / SolarDoseModel.saturationSDD))
            * SolarDoseModel.wholeBodyIUPerSDD
        print("""
        [audit] Sydney 16:54 AEDT elevation=\(elevation)° spectralRatio=\(ratio)
        [audit] 1 min, UV 3.5, 25%, type II = \(oneMinute) IU
        [audit] minutes to 1 MED at UV 3.5 = \(minutesToMED)
        [audit] linear whole-body 1-MED yield = \(linearWholeBody) IU
        [audit] same, after daily saturation = \(saturatedWholeBody) IU
        [audit] high-sun whole-body 1 MED: linear=\(highSunLinear) saturated=\(highSunSaturated) IU
        [audit] daily whole-body ceiling = \(SolarDoseModel.dailyWholeBodyCeilingIU) IU
        [audit] unknown-skin pigmentation factor = \(SolarDoseModel.pigmentationFactor(nil))
        """)
        // Breakdown: high-sun reference × (ratio / 2) sun angle ≈ linear yield.
        let decomposed = highSunLinear * ratio / 2
        #expect(abs(linearWholeBody / decomposed - 1) < 0.05)
        // Recalibration target: whole-body 1 MED at high sun within 10,000–20,000 IU.
        #expect((10_000...20_000).contains(highSunSaturated))
    }

    // MARK: - 1. 10 minutes at UV 3.5 → ~525–1,300 IU

    @Test func tenMinutesUV3_5_SydneyTimeResolved() {
        let iu = Self.run(start: Self.sydneyAfternoon, minutes: 10).estimatedEquivalentIU
        print("[audit] T1a 10 min Sydney time-resolved = \(iu) IU")
        #expect((525...1300).contains(iu))
    }

    @Test func tenMinutesUV3_5_ConstantHighSun() {
        let iu = Self.constantUVIU(uv: 3.5, minutes: 10)
        print("[audit] T1b 10 min constant UV = \(iu) IU")
        #expect((525...1300).contains(iu))
    }

    // MARK: - 2. 48 minutes at UV 3.5 → ~2,500–6,250 IU

    @Test func fortyEightMinutesUV3_5_SydneyTimeResolved() {
        let iu = Self.run(start: Self.sydneyAfternoon, minutes: 48).estimatedEquivalentIU
        print("[audit] T2a 48 min Sydney time-resolved = \(iu) IU")
        #expect((2500...6250).contains(iu))
    }

    @Test func fortyEightMinutesUV3_5_ConstantHighSun() {
        let iu = Self.constantUVIU(uv: 3.5, minutes: 48)
        print("[audit] T2b 48 min constant UV = \(iu) IU")
        #expect((2500...6250).contains(iu))
    }

    // MARK: - 3. Sydney at night → 0 IU

    @Test func sydneyAtNightProducesNothing() {
        // A stale daytime WeatherKit reading of 3.5 must not count after dark.
        let weather = Self.run(start: Self.sydneyNight, minutes: 30, source: .weatherAdjusted)
        let model = Self.run(start: Self.sydneyNight, minutes: 30, source: .clearSkyModel)
        print("[audit] T3 night weather=\(weather.estimatedEquivalentIU) model=\(model.estimatedEquivalentIU)")
        #expect(weather.estimatedEquivalentIU == 0)
        #expect(model.estimatedEquivalentIU == 0)
        #expect(weather.calculation?.erythemalDose == 0)
    }

    // MARK: - 4. Darker skin → fewer IU, longer burn time

    @Test func darkerSkinMakesLessAndBurnsLater() throws {
        let typeII = Self.run(start: Self.sydneyAfternoon, minutes: 10, skinType: .typeII).estimatedEquivalentIU
        let typeV = Self.run(start: Self.sydneyAfternoon, minutes: 10, skinType: .typeV).estimatedEquivalentIU
        let burnII = try #require(UVRiskCalculator.maxSafeExposureMinutes(uvIndex: 3.5, skinType: .typeII))
        let burnV = try #require(UVRiskCalculator.maxSafeExposureMinutes(uvIndex: 3.5, skinType: .typeV))
        print("[audit] T4 IU II=\(typeII) V=\(typeV) ratio=\(typeV / typeII); burn II=\(burnII) V=\(burnV)")
        #expect(typeV < typeII)
        #expect(burnV > burnII)
        // The displayed 48-minute "Safe Time" matches type II (or unset) at UV 3.5.
        #expect(Int(burnII.rounded()) == 48)
    }

    // MARK: - 5. More skin → more IU; more cloud → fewer IU

    @Test func moreSkinMoreIU() {
        let quarter = Self.run(start: Self.sydneyAfternoon, minutes: 10, fraction: 0.25).estimatedEquivalentIU
        let half = Self.run(start: Self.sydneyAfternoon, minutes: 10, fraction: 0.5).estimatedEquivalentIU
        print("[audit] T5a 25%=\(quarter) 50%=\(half)")
        #expect(half > quarter)
    }

    @Test func moreCloudFewerIU() {
        // Cloud is applied only to clear-sky-model UV. WeatherKit UV already
        // includes cloud, so the slider is deliberately ignored for that source.
        let clear = Self.run(start: Self.sydneyAfternoon, minutes: 10, source: .clearSkyModel, cloud: 0)
            .estimatedEquivalentIU
        let cloudy = Self.run(start: Self.sydneyAfternoon, minutes: 10, source: .clearSkyModel, cloud: 0.6)
            .estimatedEquivalentIU
        print("[audit] T5b clear=\(clear) 60% cloud=\(cloudy)")
        #expect(cloudy < clear)
    }

    // MARK: - 6. 3 hours at high UV → levels off

    @Test func longHighUVSessionLevelsOff() {
        let twoHours = Self.constantUVIU(uv: 10, minutes: 120)
        let threeHours = Self.constantUVIU(uv: 10, minutes: 180)
        let ceiling = SolarDoseModel.dailyWholeBodyCeilingIU * 0.25
        print("[audit] T6 2h=\(twoHours) 3h=\(threeHours) ceiling(25%)=\(ceiling)")
        #expect(threeHours >= twoHours)
        #expect((threeHours - twoHours) / threeHours < 0.01)
        #expect(threeHours <= ceiling + 1e-9)
    }

    // MARK: - 7. One 34 IU session at 20 ng/mL → ~+0.01 ng/mL

    @Test func thirtyFourIUGivesAboutPointZeroOneTotalSerumInput() {
        let input = 34 * SolarDoseModel.serumInputPerIU
        print("[audit] T7a 34 IU total serum input = \(input) ng/mL")
        #expect((0.005...0.02).contains(input))
    }

    @Test func thirtyFourIUAt20BaselineReachesTheBlood() throws {
        // What the dashboard really credits for a 34 IU session, with a home
        // location set (which previously triggered the incidental-sun subtraction).
        // The pre-recalibration Sydney session made ~34 IU in ~0.95 min; scale
        // the session so it makes 34 IU under the current calibration.
        let perMinute = Self.run(start: Self.sydneyAfternoon, minutes: 1).estimatedEquivalentIU
        let session = Self.run(start: Self.sydneyAfternoon, minutes: 34 / perMinute)
        #expect(abs(session.estimatedEquivalentIU - 34) < 0.5)
        let anchorDate = Self.sydneyAfternoon
        let result = VitaminDModel.computeCurrentLevel(
            anchorLevel: 20, anchorDate: anchorDate,
            currentDate: anchorDate.addingTimeInterval(400 * 86400),
            supplementPlans: [], sunSessions: [session], homeLocation: Self.sydney, skinType: .typeII)
        let delivered = result.events.reduce(0) { $0 + $1.sunExposureGain }
        print("[audit] T7b delivered over all later days = \(delivered)")
        #expect((0.005...0.02).contains(delivered))
    }

    // MARK: - 8. Sydney sessions use Sydney's date, time, and sun position

    @Test func sydneySunPositionUsesSydneyTime() {
        // Independent hand calculation: solar noon ≈ 12:53 AEDT, so 16:54 is a
        // ≈60° hour angle; with dec −23.4° and lat −33.9° that gives ≈37°.
        let elevation = SolarDoseModel.solarElevation(location: Self.sydney, date: Self.sydneyAfternoon)
        print("[audit] T8a elevation=\(elevation)")
        #expect(abs(elevation - 37.1) < 2)
        // The same instant is night in Seattle, but Sydney must still produce.
        #expect(Self.run(start: Self.sydneyAfternoon, minutes: 1).estimatedEquivalentIU > 0)
    }

    @Test func sydneySessionOnSeattlePhoneIsBookedToSydneyDate() throws {
        // SunSessionViewModel builds `SunExposureCalculation(location:samples:)`,
        // so the zone comes from the session location, whatever the phone says.
        let zone = SunExposureCalculation(location: Self.sydney).timeZoneIdentifier
        let session = Self.run(start: Self.sydneyAfternoon, minutes: 10, timeZone: zone)
        let booked = try #require(session.calculation?.dailyDoses.first?.date)
        let sydneyDay = Self.date(2026, 12, 22, 0, 0, zone: Self.sydneyZone)
        print("[audit] T8b booked day=\(booked) expected Sydney day=\(sydneyDay)")
        #expect(booked == sydneyDay)
    }

    @Test func sessionTimeZoneComesFromLocationNotDevice() {
        #expect(SunExposureCalculation(location: Self.sydney).timeZoneIdentifier == Self.sydneyZone)
        // Every curated city has a valid IANA zone.
        for city in CityDatabase.cities {
            #expect(CityDatabase.timeZoneIdentifiers[city.cityName].flatMap(TimeZone.init(identifier:)) != nil,
                    "\(city.cityName) has no valid time zone")
        }
        // Unknown places fall back to a longitude-based offset (151°E → UTC+10).
        let unknown = HomeLocation(cityName: "Somewhere", latitude: -33.9, longitude: 151.2)
        #expect(unknown.timeZone.secondsFromGMT() == 10 * 3600)
    }

    // MARK: - Display fixes

    @Test func smallGainsNeverRoundToZero() {
        #expect(UnitConversion.formattedLevelChange(0.011) == "+0.01 ng/mL")
        #expect(UnitConversion.formattedLevelChange(0.004) == "+<0.01 ng/mL")
        #expect(UnitConversion.formattedLevelChange(0.25) == "+0.25 ng/mL")
        #expect(UnitConversion.formattedLevelChange(1.26) == "+1.3 ng/mL")
        #expect(UnitConversion.formattedLevelChange(0) == "+0 ng/mL")
    }

    @Test func levelLabelMatchesTheDisplayedNumber() {
        // The dashboard shows whole ng/mL, so 19.6 displays as "20".
        let shownAs20 = VitaminDStateEstimate(estimatedLevel: 19.6, source: .modelEstimate,
                                              confidence: .low, date: Date())
        #expect(shownAs20.levelInterpretation == "Adequate")
        let shownAs19 = VitaminDStateEstimate(estimatedLevel: 19.4, source: .modelEstimate,
                                              confidence: .low, date: Date())
        #expect(shownAs19.levelInterpretation == "Low")
    }
}
