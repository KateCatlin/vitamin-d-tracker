import Foundation

/// Documents the scientific assumptions and constants used in the vitamin D model.
/// See MODELING.md for detailed scientific references.
public struct ModelingAssumptions: Codable, Sendable {

    // MARK: - Half-life and Decay

    /// Approximate half-life of circulating 25(OH)D in days.
    /// Literature range: 15-25 days. We use 21 days as a central estimate.
    /// Source: Jones KS et al., 2014; Heaney et al., 2009
    public static let halfLifeDays: Double = 21.0

    /// Daily decay rate derived from half-life.
    /// decay = 1 - 2^(-1/halfLife)
    public static var dailyDecayRate: Double {
        1.0 - pow(2.0, -1.0 / halfLifeDays)
    }

    // MARK: - Supplementation

    /// Approximate increase in serum 25(OH)D per 1000 IU/day of D3 supplementation.
    /// Literature suggests ~10 ng/mL increase per 1000 IU/day at steady state.
    /// This varies with baseline, body weight, and other factors.
    /// We model daily incremental effect proportionally.
    /// Source: Heaney et al., 2003; Holick, 2007
    public static let steadyStateRisePerThousandIU: Double = 10.0 // ng/mL per 1000 IU/day

    /// Daily incremental rise from supplementation is modeled as:
    /// dailyRise = (doseIU / 1000) * steadyStateRisePerThousandIU * dailyDecayRate
    /// This represents the daily "refill" that, at steady state, exactly offsets decay.
    public static func dailySupplementRise(doseIU: Double, vitaminDType: VitaminDType) -> Double {
        let effectiveDose = doseIU * vitaminDType.effectivenessMultiplier
        return (effectiveDose / 1000.0) * steadyStateRisePerThousandIU * dailyDecayRate
    }

    // MARK: - Sun Exposure

    /// Existing session-entry policy, NOT a biological synthesis threshold.
    /// Low-UV intervals within a session still accumulate dose.
    public static let minimumUVIndexForVitaminD: Double = 3.0

    /// Reference high-sun, small-dose slope for full-body exposure at UVI 1:
    /// 0.015 SED/min × 2 SDD/SED × SolarDoseModel.wholeBodyIUPerSDD = 96 IU/min.
    /// Not a universal biological rate. Time-resolved sessions use
    /// SolarDoseModel instead of this convenience slope.
    public static let baseIUPerMinuteAtUVI1: Double = 0.015 * 2 * SolarDoseModel.wholeBodyIUPerSDD

    /// Legacy display conversion ONLY. V2 uses independently stored equivalent IU
    /// and the same serum input per IU as supplements, released over subsequent days.
    public static let iuPerNgMLAcuteDose: Double = 1200.0

    /// Legacy compatibility constant. V2 saturation uses dose, not elapsed minutes.
    public static let maxEffectiveMinutesHighUV: Double = 30.0

    // MARK: - Baseline Estimation

    /// Default baseline vitamin D level if no lab test is available.
    /// The average American adult has ~25 ng/mL.
    /// This is adjusted by latitude and season in the BaselineEstimator.
    public static let defaultBaselineNgML: Double = 25.0

    /// Approximate steady-state contribution of diet alone, in ng/mL.
    ///
    /// NHANES 2015-16 puts mean US dietary intake (food + beverages, no
    /// supplements) at ~190 IU/day. Plugging that through the same
    /// dose-response we use for supplements (`steadyStateRisePerThousandIU`)
    /// gives ~1.9 ng/mL. We round to 2.
    ///
    /// This is used by `BaselineEstimator` to separate the diet-derived floor
    /// (which melanin does not affect) from the incidental-sun portion (which
    /// it does) when applying the Fitzpatrick skin-type adjustment.
    public static let dietaryBaselineFloorNgML: Double = 2.0

    // MARK: - Background Input (diet + incidental sun)

    /// Daily background gain in ng/mL from diet and incidental sun exposure.
    ///
    /// **Why this exists:** the supplement dose-response we use (Heaney 2003)
    /// is a *marginal* effect — measured as the rise *above* a subject's
    /// existing baseline while they continued to live normally. Without this
    /// term the model treats the supplement as the *only* input and converges
    /// toward `dose / 100` ng/mL, which is unrealistically pessimistic:
    /// NHANES 2001-04 puts the unsupplemented US mean at ~24 ng/mL, not 0.
    ///
    /// **How it's derived:** the value is whatever daily input is needed to
    /// hold a person at `baselineNgML` against decay. By construction,
    /// `baselineNgML × dailyDecayRate` exactly cancels decay at that level,
    /// so with no supplement and no tracked sun the model sits at the
    /// baseline rather than drifting to zero.
    ///
    /// `baselineNgML` should come from `BaselineEstimator.estimateBaseline`,
    /// re-evaluated per day so it tracks season, latitude, and skin type.
    public static func dailyBackgroundRise(forBaselineNgML baselineNgML: Double) -> Double {
        return baselineNgML * dailyDecayRate
    }

    // MARK: - UV Risk

    /// Standard Erythemal Dose (SED) values for sunburn threshold.
    /// Fair skin (Fitzpatrick type I-II): ~2-3 SED to minimal erythema
    /// Medium skin (type III-IV): ~4-5 SED
    /// Dark skin (type V-VI): ~8-10 SED
    /// We default to a conservative 2.5 SED for safety warnings (Fitzpatrick type II).
    /// When a Fitzpatrick type is known, use its specific threshold instead.
    public static let defaultSunburnThresholdSED: Double = 2.5

    /// Returns the sunburn threshold for a given Fitzpatrick skin type,
    /// or the conservative default if skin type is unknown.
    public static func sunburnThreshold(for skinType: FitzpatrickSkinType?) -> Double {
        skinType?.sunburnThresholdSED ?? defaultSunburnThresholdSED
    }

    /// Returns the vitamin D production multiplier for a given Fitzpatrick skin type,
    /// or the median of the six modeled multipliers if skin type is unknown.
    public static func vitaminDProductionMultiplier(for skinType: FitzpatrickSkinType?) -> Double {
        if let skinType { return skinType.vitaminDProductionMultiplier }
        return (FitzpatrickSkinType.typeIII.vitaminDProductionMultiplier
            + FitzpatrickSkinType.typeIV.vitaminDProductionMultiplier) / 2
    }

    /// One SED = 100 J/m² of erythemally weighted UV.
    /// At UV index N, erythemal irradiance ≈ N × 25 mW/m² = N × 0.025 W/m².
    /// SED accumulation per minute ≈ UVI × 0.025 × 60 / 100 = UVI × 0.015
    public static let sedPerMinutePerUVI: Double = 0.015

    // MARK: - Display

    /// Human-readable summary of the model.
    public static var summary: String {
        """
        Vitamin D Estimation Model Summary
        ===================================
        • Half-life of 25(OH)D: \(halfLifeDays) days
        • Daily decay rate: \(String(format: "%.4f", dailyDecayRate)) (\(String(format: "%.1f", dailyDecayRate * 100))%)
        • Supplement effect: ~\(Int(steadyStateRisePerThousandIU)) ng/mL rise per 1000 IU/day D3 at steady state (marginal, on top of baseline)
        • D2 effectiveness: 50% of D3
        • Background input: diet (~190 IU/day) + incidental sun, sized so the model holds the location/season/skin-type baseline with no supplement
        • Sun production: calculated minute by minute from UV index, sun angle, exposed skin, and time
        • Sun calibration: ~1,000 IU for 1/4 of a sunburn dose on 1/4 of the body (fair skin, high sun); whole-body production levels off at ~\(Int(SolarDoseModel.dailyWholeBodyCeilingIU).formatted()) IU per day
        • Sun response: same blood-level effect per IU as D3 supplements, added gradually over the following weeks
        • Logged sun sessions add to the baseline (routine incidental sun is already included in it)
        • Skin type and production: darker skin makes modestly less vitamin D (type VI ≈ 23% less than type II; Young et al. 2020)
        • Time to Burn: minutes until the sunburn dose for your skin type (\(String(format: "%.1f", FitzpatrickSkinType.typeI.sunburnThresholdSED))–\(String(format: "%.0f", FitzpatrickSkinType.typeVI.sunburnThresholdSED)) SED, type I–VI)
        • Default sunburn threshold: \(defaultSunburnThresholdSED) SED (type II / fair skin) if skin type is not set
        • Level labels (IOM 2011): under 12 ng/mL very low, 12–19 low, 20 or more adequate for most people
        • Default baseline (no lab data): \(Int(defaultBaselineNgML)) ng/mL, adjusted by latitude/season/skin type

        ⚠️ This model provides rough estimates only. It is NOT medical advice.
        Consult a healthcare provider for vitamin D testing and supplementation guidance.
        """
    }
}
