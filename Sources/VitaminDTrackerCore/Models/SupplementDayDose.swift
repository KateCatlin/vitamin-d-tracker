import Foundation

/// What the user took on a day that differed from their plan.
public struct SupplementDayDose: Codable, Equatable, Sendable {
    /// Total for the day.
    public var doseIU: Double
    /// Nil when it was the same type as the plan.
    public var vitaminDType: VitaminDType?

    public init(doseIU: Double, vitaminDType: VitaminDType? = nil) {
        self.doseIU = doseIU
        self.vitaminDType = vitaminDType
    }

    /// Earlier versions saved only the amount, as a plain number.
    public init(from decoder: Decoder) throws {
        if let amount = try? decoder.singleValueContainer().decode(Double.self) {
            self.init(doseIU: amount)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(doseIU: try container.decode(Double.self, forKey: .doseIU),
                  vitaminDType: try container.decodeIfPresent(VitaminDType.self, forKey: .vitaminDType))
    }

    /// Nil when this is just the usual dose.
    public func differing(from plan: SupplementPlan) -> SupplementDayDose? {
        let type = vitaminDType == plan.vitaminDType ? nil : vitaminDType
        return doseIU == plan.dailyDoseIU && type == nil ? nil : SupplementDayDose(doseIU: doseIU, vitaminDType: type)
    }
}
