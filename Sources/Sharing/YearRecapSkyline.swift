import CoreGraphics

/// The year as twelve islands standing in the water, each as tall as its month was busy.
/// This is where they stand at one instant, in points from the top left.
struct YearRecapSkyline: Equatable {
    struct Tower: Equatable {
        var frame: CGRect
        var radius: CGFloat
        /// How visible it is, and how much of that is because it is new.
        var light = 1.0
        var fresh = 0.0
    }
    /// The part of the screen that the year stands in.
    struct Plot: Equatable {
        var left, right, ground, height: CGFloat
        /// How many months fit between the edges.
        var months = 12.0

        var step: CGFloat { (right - left) / months }

        func middle(of month: Int) -> CGFloat { left + (CGFloat(month) + 0.5) * step }

        /// Even the smallest month is a whole drop, and the others grow from there.
        func tower(_ month: Int, height share: Double, width: CGFloat) -> CGRect {
            let height = width + max(height - width, 0) * share
            return CGRect(x: middle(of: month) - width / 2, y: ground - height, width: width, height: height)
        }

        func mixed(with other: Self, _ amount: Double) -> Self {
            func mix(_ part: (Self) -> CGFloat) -> CGFloat { YearRecapMotion.mix(part(self), part(other), amount) }
            return Self(left: mix(\.left), right: mix(\.right), ground: mix(\.ground), height: mix(\.height),
                        months: YearRecapMotion.mix(CGFloat(months), CGFloat(other.months), amount))
        }
    }

    let plot: Plot
    let towers: [Tower]

    /// Takes what was used in each month, and where the card shows its curve and each month's days.
    init(_ pose: YearRecapFilmPose, amounts: [Double], screen: CGSize, curve: CGRect, blocks: [CGRect], scale: CGFloat) {
        let most = max(amounts.max() ?? 0, .leastNonzeroMagnitude)
        guard pose.playing else {
            // Behind the title the whole year stands below the screen, and only its tops look in.
            let plot = Plot(left: -screen.width * 0.03, right: screen.width * 1.03, ground: screen.height * 1.06, height: screen.height * 0.50)
            self.plot = plot
            towers = amounts.enumerated().map { month, amount in
                // From the middle outward when they come, and from December to January when they go.
                let risen = YearRecapMotion.glide(pose.time - 0.30 - 0.05 * abs(Double(month) - 5.5), 1.7)
                let wait = 0.5 * Double(11 - month) / 11
                var frame = plot.tower(month, height: amount / most, width: plot.step * 0.72)
                frame.origin.y += (screen.height * 1.08 - frame.minY) * (1 - risen * (1 - YearRecapMotion.ease(pose.dim, wait, wait + 0.5)))
                return Tower(frame: frame, radius: frame.width / 2)
            }
            return
        }
        // The view widens as the year fills up, so that everything up to now is always in it.
        let stage = Plot(left: screen.width * 0.06, right: screen.width * 0.94, ground: screen.height * 0.84, height: screen.height * 0.41,
                         months: 5 + 7 * YearRecapMotion.ease(pose.month, 1.5, 11.2))
        let plot = stage.mixed(with: Plot(left: curve.minX, right: curve.maxX, ground: curve.maxY, height: curve.height), pose.gather)
        self.plot = plot
        let grown = amounts.indices.map { pose.grown($0) }
        // A month is as tall as its share of the record so far, so each new record makes the others shrink while it rises.
        let records = amounts.indices.map { max(amounts[...$0].max() ?? 0, .leastNonzeroMagnitude) }
        func share(_ month: Int) -> Double {
            amounts.indices.dropFirst(month + 1).reduce(amounts[month] / records[month]) {
                YearRecapMotion.mix($0, amounts[month] / records[$1], YearRecapMotion.clamp(grown[$1]))
            } * grown[month]
        }
        let busiest = amounts.firstIndex(of: most)
        towers = amounts.indices.map { month in
            let (amount, grown, age) = (amounts[month], grown[month], pose.month - Double(month))
            // Every month is a small dot until it comes, and a month without any use stays one.
            let width = plot.step * (amount > 0 ? YearRecapMotion.mix(0.10, 0.64, YearRecapMotion.clamp(grown * 2.5)) : 0.10)
            let current = YearRecapMotion.ease(age, 0, 0.2) * (1 - YearRecapMotion.ease(age, 1, 1.5))
            let light = YearRecapMotion.mix(0.86 + 0.14 * current, month == busiest ? 1 : 0.55, pose.peak)
            let settled = YearRecapMotion.clamp((YearRecapMotion.ease(pose.settle, 0, 0.85) * 15 - Double(month)) / 3)
            return Tower(frame: YearRecapMotion.mix(plot.tower(month, height: share(month), width: width), blocks[month], pose.turn),
                         radius: YearRecapMotion.mix(width / 2, 1.5 * scale, pose.turn),
                         light: YearRecapMotion.mix(light, 1, pose.gather) * YearRecapMotion.mix(0.45 * (1 - pose.turn), 1, amount > 0 ? YearRecapMotion.clamp(grown * 4) : 0)
                             * pose.axis * (1 - settled),
                         fresh: (current * exp(-max(age - 0.3, 0) * 1.5) + (month == busiest ? pose.peak : 0)) * (1 - pose.turn))
        }
    }
}
