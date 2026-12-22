import Foundation

/// Calculates estimated vitamin D production from sun exposure sessions.
///
/// The model considers:
/// - UV index
/// - Exposed skin fraction
/// - Cloud cover
/// - Dose-based normalized saturation
/// - Fitzpatrick skin type (melanin reduces UV-B absorption)
///
/// See MODELING.md for scientific references and methodology.
public struct SunExposureCalculator {

    /// Reference constant-UV convenience calculation. Live sessions use
    /// SolarDoseModel's versioned samples, sun angle, and shared daily saturation.
    ///
    /// - Parameters:
    ///   - uvIndex: Clear-sky UV index; this API applies cloud attenuation.
    ///   - skinExposureFraction: Fraction of body surface area exposed (0.0-1.0).
    ///   - cloudCoverFraction: Cloud cover fraction (0.0 = clear, 1.0 = overcast).
    ///   - durationMinutes: Duration of exposure in minutes.
    ///   - skinType: User's Fitzpatrick skin type (nil uses the median multiplier).
    /// - Returns: Eventual serum input, released over later days, in ng/mL.
    public static func estimateVitaminDGain(
        uvIndex: Double,
        skinExposureFraction: Double,
        cloudCoverFraction: Double,
        durationMinutes: Double,
        skinType: FitzpatrickSkinType? = nil
    ) -> Double {
        guard uvIndex.isFinite, skinExposureFraction.isFinite, cloudCoverFraction.isFinite,
              durationMinutes.isFinite, uvIndex > 0, skinExposureFraction > 0, durationMinutes > 0 else {
            return 0.0
        }

        // Cloud cover reduces effective UV
        // Thin clouds: ~75% transmission, thick overcast: ~25%
        // Linear model: effective UV = UV * (1 - 0.75 * cloudCover)
        let cloudFactor = 1.0 - 0.75 * min(max(cloudCoverFraction, 0.0), 1.0)

        let effectiveUV = uvIndex * cloudFactor

        // Base production rate in IU/minute
        let baseRate = ModelingAssumptions.baseIUPerMinuteAtUVI1

        // Fitzpatrick skin type multiplier — darker skin produces less vitamin D
        let skinTypeMultiplier = SolarDoseModel.pigmentationFactor(skinType)

        // Production rate scales with UV index, skin exposure, and skin type
        let productionRateIUPerMin = baseRate * effectiveUV * min(max(skinExposureFraction, 0.0), 1.0) * skinTypeMultiplier

        // Apply diminishing returns for long sessions
        // Saturation is driven by dose, not an arbitrary 30-minute cutoff.
        let effectiveDuration = effectiveDurationMinutes(
            durationMinutes: durationMinutes,
            uvIndex: effectiveUV
        )

        // Total IU produced
        let totalIU = productionRateIUPerMin * effectiveDuration

        // Match supplement input conversion; this is not an instant blood rise.
        let ngMLGain = totalIU * SolarDoseModel.serumInputPerIU

        return max(ngMLGain, 0.0)
    }

    /// Calculate effective duration accounting for diminishing returns.
    ///
    /// Model: tau * (1 - exp(-duration / tau)); initial slope is exactly one.
    /// The reference spectrum has 2 SDD per SED; the characteristic dose is
    /// SolarDoseModel.saturationSDD.
    static func effectiveDurationMinutes(
        durationMinutes: Double,
        uvIndex: Double
    ) -> Double {
        guard uvIndex > 0 else { return 0.0 }

        let timeConstant = SolarDoseModel.saturationSDD / (uvIndex * 0.015 * 2)

        // Saturating exponential
        let effective = timeConstant * (-expm1(-durationMinutes / timeConstant))

        return effective
    }

    /// Estimate real-time vitamin D gain rate in ng/mL per minute.
    ///
    /// - Parameters:
    ///   - uvIndex: Current UV index.
    ///   - skinExposureFraction: Fraction of skin exposed.
    ///   - cloudCoverFraction: Cloud cover fraction.
    ///   - elapsedMinutes: Minutes already spent in the sun.
    ///   - skinType: User's Fitzpatrick skin type (nil uses the median multiplier).
    /// - Returns: Estimated gain rate in ng/mL per minute.
    public static func currentGainRate(
        uvIndex: Double,
        skinExposureFraction: Double,
        cloudCoverFraction: Double,
        elapsedMinutes: Double,
        skinType: FitzpatrickSkinType? = nil
    ) -> Double {
        // Get gain at current time and 1 minute later
        let gainNow = estimateVitaminDGain(
            uvIndex: uvIndex,
            skinExposureFraction: skinExposureFraction,
            cloudCoverFraction: cloudCoverFraction,
            durationMinutes: elapsedMinutes,
            skinType: skinType
        )
        let gainNext = estimateVitaminDGain(
            uvIndex: uvIndex,
            skinExposureFraction: skinExposureFraction,
            cloudCoverFraction: cloudCoverFraction,
            durationMinutes: elapsedMinutes + 1.0,
            skinType: skinType
        )
        return gainNext - gainNow
    }
}
