import Foundation

/// Converts between vitamin D measurement units.
public struct UnitConversion {

    /// Convert ng/mL to nmol/L.
    /// Factor: 1 ng/mL = 2.496 nmol/L
    public static func ngMLToNmolL(_ ngML: Double) -> Double {
        ngML * 2.496
    }

    /// Convert nmol/L to ng/mL.
    public static func nmolLToNgML(_ nmolL: Double) -> Double {
        nmolL / 2.496
    }

    /// Normalize any test result to ng/mL.
    public static func toNgML(value: Double, unit: VitaminDUnit) -> Double {
        switch unit {
        case .ngPerML:
            return value
        case .nmolPerL:
            return nmolLToNgML(value)
        }
    }

    /// Normalize any test result to nmol/L.
    public static func toNmolL(value: Double, unit: VitaminDUnit) -> Double {
        switch unit {
        case .ngPerML:
            return ngMLToNmolL(value)
        case .nmolPerL:
            return value
        }
    }

    /// Convert IU of vitamin D to micrograms.
    /// 1 µg = 40 IU
    public static func iuToMicrograms(_ iu: Double) -> Double {
        iu / 40.0
    }

    /// Convert micrograms of vitamin D to IU.
    public static func microgramsToIU(_ mcg: Double) -> Double {
        mcg * 40.0
    }

    /// Formats vitamin D from the sun such as "+58 IU". A real but tiny amount
    /// shows as "+<1 IU" so that it never looks like nothing.
    public static func formattedIUGain(_ iu: Double) -> String {
        guard iu.isFinite, iu > 0 else { return "+0 IU" }
        return iu < 1 ? "+<1 IU" : String(format: "+%.0f IU", iu)
    }

    /// Formats a blood-level change such as "+0.01 ng/mL" with enough precision
    /// that a real gain never displays as "+0.0". Gains of 1 ng/mL or more use
    /// one decimal, smaller gains two, and anything that would round to 0.00 shows "<0.01".
    public static func formattedLevelChange(_ ngML: Double) -> String {
        guard ngML.isFinite, ngML > 0 else { return "+0 ng/mL" }
        if ngML < 0.005 { return "+<0.01 ng/mL" }
        if ngML < 1 { return String(format: "+%.2f ng/mL", ngML) }
        return String(format: "+%.1f ng/mL", ngML)
    }
}
