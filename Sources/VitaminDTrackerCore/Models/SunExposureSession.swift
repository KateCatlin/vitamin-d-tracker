import Foundation

/// Represents a tracked sun exposure session.
public struct SunExposureSession: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Location during the session.
    public var location: HomeLocation
    /// Start time of the session.
    public var startTime: Date
    /// End time (nil if session is still active).
    public var endTime: Date?
    /// Fraction of skin exposed (0.0 to 1.0).
    /// Approximate uncovered body surface; clothing alone does not specify UV geometry.
    public var skinExposureFraction: Double
    /// Cloud cover fraction (0.0 = clear sky, 1.0 = fully overcast).
    public var cloudCoverFraction: Double
    /// Estimated UV index during the session.
    public var estimatedUVIndex: Double
    /// Legacy recorded serum credit; zero immediate serum change for v2 sessions.
    /// V2 potential future input is stored separately in calculation.serumInput.
    public var estimatedVitaminDGain: Double
    /// Whether the session was completed (vs abandoned/cancelled).
    public var isCompleted: Bool
    /// Absent on legacy sessions, whose recorded gains must not be reinterpreted.
    public var calculation: SunExposureCalculation?
    /// True when the user told Claude about it. Nil on every other session.
    public var addedByClaude: Bool?

    public init(
        id: UUID = UUID(),
        location: HomeLocation,
        startTime: Date = Date(),
        endTime: Date? = nil,
        skinExposureFraction: Double = 0.25,
        cloudCoverFraction: Double = 0.0,
        estimatedUVIndex: Double = 0.0,
        estimatedVitaminDGain: Double = 0.0,
        isCompleted: Bool = false,
        calculation: SunExposureCalculation? = nil,
        addedByClaude: Bool? = nil
    ) {
        self.id = id
        self.location = location
        self.startTime = startTime
        self.endTime = endTime
        self.skinExposureFraction = skinExposureFraction
        self.cloudCoverFraction = cloudCoverFraction
        self.estimatedUVIndex = estimatedUVIndex
        self.estimatedVitaminDGain = estimatedVitaminDGain
        self.isCompleted = isCompleted
        self.calculation = calculation
        self.addedByClaude = addedByClaude
    }

    /// Duration of the session in seconds.
    public var durationSeconds: TimeInterval {
        let end = endTime ?? Date()
        return end.timeIntervalSince(startTime)
    }

    /// Duration of the session in minutes.
    public var durationMinutes: Double {
        durationSeconds / 60.0
    }

    public var estimatedEquivalentIU: Double {
        calculation?.equivalentIU ?? estimatedVitaminDGain * 1200.0
    }

    /// Total blood-level change this session contributes, in ng/mL. For v2
    /// sessions it arrives gradually over the following days; legacy sessions
    /// credited it immediately. Use this for display, not estimatedVitaminDGain.
    public var estimatedSerumInput: Double {
        calculation?.serumInput ?? estimatedVitaminDGain
    }
}
