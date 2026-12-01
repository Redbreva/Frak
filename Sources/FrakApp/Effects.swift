import simd

struct Particle {
    var p: SIMD2<Float>
    var v: SIMD2<Float>
    var size: Float
    var color: RGBA
    var life: Float
    var maxLife: Float
    var gravity: Float
    var spin: Float
    var angle: Float
    var kind: Int
}

struct FlashLight {
    var p: SIMD2<Float>
    var radius: Float
    var color: RGBA
    var intensity: Float
    var life: Float
    var maxLife: Float
}

final class Effects {
    var particles: [Particle] = []
    var lights: [FlashLight] = []
    var shake: Float = 0
    var screenFlash = RGBA(0, 0, 0, 0)
    private var seed: UInt64 = 0xD1B54A32D192ED03

    func reset() {
        particles.removeAll(keepingCapacity: true)
        lights.removeAll(keepingCapacity: true)
        shake = 0
        screenFlash = RGBA(0, 0, 0, 0)
    }

    func rand() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float((seed >> 11) & 0xFFFF) / 65536
    }

    func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * rand() }

    func burst(at p: SIMD2<Float>, color c: RGBA, count: Int = 18, speed: Float = 220, size: Float = 6, gravity: Float = 260) {
        for _ in 0..<count {
            let a = r(0, .pi * 2), sp = r(speed * 0.35, speed)
            particles.append(Particle(
                p: p, v: SIMD2(cosf(a), sinf(a)) * sp, size: r(size * 0.5, size * 1.3),
                color: c, life: r(0.28, 0.56), maxLife: 0.56, gravity: gravity,
                spin: r(-8, 8), angle: r(0, 6.28), kind: Int(r(0, 2))
            ))
        }
        lights.append(FlashLight(p: p, radius: 130, color: c, intensity: 1.4, life: 0.22, maxLife: 0.22))
    }

    func sparks(at p: SIMD2<Float>, count: Int = 10, color c: RGBA, speed: Float = 170) {
        for _ in 0..<count {
            let a = r(0, .pi * 2), sp = r(speed * 0.3, speed)
            particles.append(Particle(
                p: p, v: SIMD2(cosf(a), sinf(a)) * sp, size: r(3, 5.5),
                color: glow(c, 1.5), life: r(0.16, 0.34), maxLife: 0.34, gravity: 180,
                spin: 0, angle: a, kind: 1
            ))
        }
    }

    func dustPuff(at p: SIMD2<Float>, color c: RGBA) {
        for i in 0..<6 {
            let dir: Float = i < 3 ? -1 : 1
            particles.append(Particle(
                p: p + SIMD2(dir * r(2, 8), 2),
                v: SIMD2(dir * r(25, 65), r(12, 42)),
                size: r(5, 9), color: c, life: r(0.22, 0.36), maxLife: 0.36,
                gravity: -20, spin: 0, angle: 0, kind: 0
            ))
        }
    }

    func update(dt: Float) {
        shake = max(0, shake - dt * 28)
        screenFlash *= powf(0.02, dt)
        var i = 0
        while i < particles.count {
            particles[i].life -= dt
            if particles[i].life <= 0 {
                particles.swapAt(i, particles.count - 1)
                particles.removeLast()
                continue
            }
            particles[i].v.y -= particles[i].gravity * dt
            particles[i].p += particles[i].v * dt
            particles[i].angle += particles[i].spin * dt
            i += 1
        }
        var j = 0
        while j < lights.count {
            lights[j].life -= dt
            if lights[j].life <= 0 {
                lights.swapAt(j, lights.count - 1)
                lights.removeLast()
                continue
            }
            j += 1
        }
    }

    func draw(into b: inout SpriteBatch) {
        for p in particles {
            let k = max(0, min(1, p.life / p.maxLife))
            switch p.kind {
            case 0:
                b.sprite("dot", x: p.p.x, y: p.p.y, w: p.size * k * 1.4, h: p.size * k * 1.4, color: p.color * k)
            default:
                let sp = max(1, simd_length(p.v))
                b.sprite("spark", x: p.p.x, y: p.p.y, w: p.size * (1.2 + sp * 0.008), h: p.size * 0.45 * k,
                         rotation: atan2f(p.v.y, p.v.x), color: p.color * k)
            }
        }
    }
}
