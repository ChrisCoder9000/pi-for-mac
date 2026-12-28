import Testing
@testable import CraCore

@Suite struct AppearanceGlyphMotionTests {
    typealias M = AppearanceGlyphMotion

    /// Arc's chosen Auto glyph: the three sparkles shrink and spring back one after another, the big one first, every
    /// 1.5 s, and the twinkle is the same each cycle.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1220"))
    func autosSparklesTwinkleInTurnEveryCycleAndAHalf() {
        let stars = M.stars("auto")
        #expect(stars.count == 3)
        #expect(stars.map(\.start) == stars.map(\.start).sorted(), "they go in turn")
        #expect(stars[0].halfWidth > stars[1].halfWidth && stars[1].halfWidth > stars[2].halfWidth, "the big one first")
        #expect(stars.map(\.start) == [0, 10.0 / 60, 22.0 / 60])
        #expect(M.period == 1.5)
        let minima = [0.5179491624, 0.3042823647, 0.3042823647]
        for (i, star) in stars.enumerated() {
            #expect(M.scale(star, at: -1) == 1 && M.scale(star, at: star.start) == 1)
            let smallestAt = star.start + 19.5 / 60
            #expect(abs(M.scale(star, at: smallestAt) - minima[i]) < 1e-7)
            #expect(abs(M.scale(star, at: smallestAt + M.period) - minima[i]) < 1e-7)
            #expect(abs(M.scale(star, at: star.start + 68.0 / 60) - 1) < 1e-9)
        }
        let bigSmallest = 19.5 / 60
        #expect(M.scale(stars[0], at: bigSmallest) < 0.6 && M.scale(stars[2], at: bigSmallest) == 1)
    }

    /// Coming back, a star goes a little past its size before it settles, as Arc's do (about 3 % over), and never
    /// further than 6 %.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1220"))
    func aStarSpringsBackALittlePastItsSize() {
        let star = M.stars("auto")[0]
        let grown = stride(from: 0.0, through: 1.5, by: 0.005).map { M.scale(star, at: $0) }
        let most = grown.max() ?? 0
        #expect(most > 1.01 && most < 1.06)
    }

    /// Arc's chosen Dark glyph: only the moon's two stars twinkle, the one at the right first, and they all but vanish.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1220"))
    func darksMoonStaysAndItsStarsTwinkle() {
        let stars = M.stars("dark")
        #expect(stars.count == 2)
        #expect(stars[0].centreX > stars[1].centreX && stars[0].start < stars[1].start)
        #expect(stars.map(\.start) == [0, 14.0 / 60])
        for star in stars {
            // The curve goes below 30% before returning to the key at frame 27.
            #expect(abs(M.scale(star, at: star.start + 19.5 / 60) - 0.14773894) < 1e-7)
            #expect(abs(M.scale(star, at: star.start + 27.0 / 60) - 0.3) < 1e-7)
            #expect(abs(M.scale(star, at: star.start + 50.0 / 60) - 1.05866) < 1e-7)
            #expect(M.scale(star, at: 1.49) == 1)
        }
        #expect(M.stars("light").isEmpty)
    }

    /// Arc's chosen Light glyph: the sun turns clockwise 45° in 59 frames, one ray to the next each second.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1220"))
    func theSunTurnsARayASecond() {
        #expect(M.sunAngle(at: 0) == 0)
        #expect(M.sunAngle(at: 1) == 45)
        #expect(M.sunAngle(at: 59.0 / 60) == 45)
        #expect(M.sunAngle(at: 59.5 / 60) == 45)
        #expect(abs(M.sunAngle(at: 2.5) - 112.88135593) < 1e-7)
        #expect(M.sunAngle(at: 8) == 0, "a full turn in 8 s")
        #expect(M.sunAngle(at: -1) == 0)
    }

    /// Arc's Auto sparkles have the big star at the lower left; macOS 26's symbol has it at the lower right, so Cra
    /// flips that one glyph, and the stars are where they sit on the flipped symbol.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1220"))
    func autosSparklesFaceAsArcs() {
        #expect(M.mirrored("auto") && !M.mirrored("light") && !M.mirrored("dark"))
        let big = M.stars("auto")[0], next = M.stars("auto")[1]
        #expect(big.centreX < 0.5 && big.centreY > 0.5, "the big star at the lower left")
        #expect(next.centreX > big.centreX && next.centreY < big.centreY, "the next to its upper right")
    }
}
