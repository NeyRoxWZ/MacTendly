import Foundation

/// Projection à partir des fichiers traités par le moteur, après la préparation.
public struct ScanTimeEstimate: Sendable {
    public init() {}

    public struct Prediction: Sendable {
        public let updatedAt: TimeInterval
        let secondsRemaining: TimeInterval

        public func displaySeconds(at now: TimeInterval) -> TimeInterval? {
            let age = now - updatedAt
            let remaining = secondsRemaining - age
            guard age < 8, remaining > 0 else { return nil }
            // Une durée indicative, arrondie vers le haut et toujours positive.
            let unit: TimeInterval = remaining < 60 ? 5 : 15
            return (remaining / unit).rounded(.up) * unit
        }
    }

    private var sample: (fraction: Double, time: TimeInterval)?
    private var secondsPerScan: Double?
    public private(set) var prediction: Prediction?

    public mutating func record(_ fraction: Double, at time: TimeInterval) {
        guard fraction < 1 else {
            prediction = nil
            return
        }
        guard let sample else {
            self.sample = (fraction, time)
            return
        }
        let elapsed = time - sample.time
        let advance = fraction - sample.fraction
        guard elapsed >= 3, advance > 0 else { return }
        if secondsPerScan == nil, advance < 0.02 { return }
        let pace = elapsed / advance
        // Garde une part du rythme précédent pour atténuer les variations entre fichiers.
        let smoothedPace = secondsPerScan.map { ($0 + pace) / 2 } ?? pace
        secondsPerScan = smoothedPace
        self.sample = (fraction, time)
        prediction = Prediction(updatedAt: time, secondsRemaining: (1 - fraction) * smoothedPace)
    }
}
