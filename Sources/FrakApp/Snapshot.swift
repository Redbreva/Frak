import AppKit
import BBCFrame
import FrakCore
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Renders staged verification screenshots headlessly (`FrakApp --snapshot <dir>`). Take the docs pictures with
/// `-controlMode keys` so the strip shows the default.
enum Snapshot {
    static func run(outputDirectory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("snapshot: no Metal device")
            return
        }
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audio = AudioEngine()
        audio.masterMuted = true
        let input = InputManager()
        let scene = GameScene(renderer: renderer, audio: audio, input: input)
        // The BBC frame at 2x: a 2048 x 1536 picture over the 128-pixel strip.
        let points = FrameLayout.logical
        let px = (w: 2048, h: 1664)
        let layout = FrameLayout.fit(points)
        scene.debugSetView(layout.picture.size, pixelHeight: layout.picture.height * 2)
        scene.stripRect = layout.strip
        scene.hostViewSize = points
        let frame = FrameData()

        func shoot(_ name: String) {
            scene.buildFrame(frame)
            frame.picturePx = layout.picturePixels(viewSize: points, targetWidth: px.w, targetHeight: px.h)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: renderer.outputFormat, width: px.w, height: px.h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let tex = device.makeTexture(descriptor: d), let cb = renderer.queue.makeCommandBuffer() else { return }
            renderer.render(frame, to: tex, commandBuffer: cb)
            cb.commit()
            cb.waitUntilCompleted()
            var bytes = [UInt8](repeating: 0, count: px.w * px.h * 4)
            tex.getBytes(&bytes, bytesPerRow: px.w * 4, from: MTLRegionMake2D(0, 0, px.w, px.h), mipmapLevel: 0)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
            guard let ctx = CGContext(data: &bytes, width: px.w, height: px.h, bitsPerComponent: 8, bytesPerRow: px.w * 4, space: cs,
                                      bitmapInfo: info), let img = ctx.makeImage() else { return }
            let url = dir.appendingPathComponent(name + ".png")
            if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, img, nil)
                CGImageDestinationFinalize(dest)
            }
            print("wrote \(url.path)")
        }

        // The title page in both pictures, and its F5-F7 pages
        scene.debugAdvanceTitle(2.0)
        shoot("00_title")
        scene.displayMode = .micro
        shoot("01_title_micro")
        scene.displayMode = .modern
        scene.pressKey(5)
        shoot("08_high_scores")
        scene.pressKey(6)
        shoot("09_controls")
        scene.pressKey(7)
        shoot("10_cast")
        scene.displayMode = .micro
        shoot("10_cast_micro")
        scene.displayMode = .modern
        scene.pressKey(7)

        scene.startGame()
        let e = scene.engine

        // Level 1 (Screen 1 — exact 1984 F-R-A-K-! layout + BOTH dagger travel directions):
        e.jumpToStage(1, playingImmediately: true)
        e.forceAddScore(1450)
        e.setTestState(pos: e.level.startPos, facing: .right)
        e.spawnTestHazard(.balloon, pos: Vec2(490, 390), vel: Vec2(0, -82))
        e.spawnTestHazard(.dagger, pos: Vec2(280, 190), vel: Vec2(-92, 118))  // top-right -> bottom-left
        e.spawnTestHazard(.dagger, pos: Vec2(430, 190), vel: Vec2(92, 118))   // top-left  -> bottom-right
        e.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: true))
        scene.debugPump(seconds: 0.14, input: InputState(fireHeld: true))
        shoot("02_level1_frak")

        // Level 2 (Exact 1984 Jungle Canopy — seamless logs, ropes, Poglets)
        e.jumpToStage(2, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(576.0, 372.0), facing: .right)
        e.spawnTestHazard(.balloon, pos: Vec2(500.0, 290), vel: Vec2(0, -82))
        scene.debugPump(seconds: 0.25)
        shoot("03_level2_ropes")

        // Level 3 (Exact 1984 City Skyline — hourglass cornices, chains, Hooters)
        e.jumpToStage(3, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(660.0, 450.0), facing: .left)
        e.spawnTestHazard(.dagger, pos: Vec2(480.0, 220), vel: Vec2(92, 118))
        scene.debugPump(seconds: 0.1)
        shoot("04_level3_chains")

        // Iconic "FRAK!" Death Speech Bubble
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(160.0, 262.0), facing: .right)
        e.triggerTestDeath(.fatalFall)
        scene.debugPump(seconds: 0.1)
        shoot("05_frak_death")

        // Lights Out Darkness
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(160.0, 262.0), facing: .right)
        e.forceTimer(0, lightsOut: true)
        scene.debugPump(seconds: 0.6)
        shoot("06_lights_out")

        // Loop 1 Twist: Upside-Down Stage 4
        e.jumpToStage(4, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        e.spawnTestHazard(.balloon, pos: Vec2(490.0, 380), vel: Vec2(0, -82))
        scene.debugPump(seconds: 0.1)
        shoot("07_upside_down")

        // The BBC Micro picture: stages 1-3, and the loop twists (upside down, monochrome)
        e.jumpToStage(1, playingImmediately: true)
        e.setTestLives(3)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        e.spawnTestHazard(.balloon, pos: Vec2(490.0, 390), vel: Vec2(0, -82))
        e.spawnTestHazard(.dagger, pos: Vec2(280, 190), vel: Vec2(-92, 118))  // top-right -> bottom-left
        e.spawnTestHazard(.dagger, pos: Vec2(430, 190), vel: Vec2(92, 118))   // top-left  -> bottom-right
        scene.debugPump(seconds: 0.08)
        scene.displayMode = .micro
        shoot("11_micro_l1")

        e.jumpToStage(2, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(576.0, 372.0), facing: .right)
        scene.debugPump(seconds: 0.1)
        shoot("11_micro_l2")

        e.jumpToStage(3, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(660.0, 450.0), facing: .left)
        scene.debugPump(seconds: 0.1)
        shoot("11_micro_l3")

        e.jumpToStage(4, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        scene.debugPump(seconds: 0.1)
        shoot("11_micro_upside_down")

        e.jumpToStage(8, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(576.0, 372.0), facing: .right)
        scene.debugPump(seconds: 0.1)
        shoot("11_micro_monochrome")
        scene.displayMode = .modern

        // The pause screen
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        scene.debugPump(seconds: 0.1)
        scene.debugPause()
        shoot("12_pause")
        scene.pressKey(2)

        // Game over (a score of nothing, so it doesn't make the table): the last Trogg falls
        scene.startGame()
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: Vec2(160.0, 262.0), facing: .right)
        e.setTestLives(1)
        e.triggerTestDeath(.fatalFall)
        scene.debugPump(seconds: 4)
        scene.debugClearEffects()
        shoot("14_game_over")

        // F11 with a score that makes the table: the initials, with the secret phrase; nothing is recorded
        scene.startGame()
        e.jumpToStage(2, playingImmediately: true)
        e.forceAddScore(48_250)
        scene.debugPump(seconds: 0.1)
        scene.pressKey(11)
        scene.debugClearEffects()
        shoot("13_initials")
        scene.returnToTitle()
        scene.debugAdvanceTitle(0.5)
        scene.pressKey(5)
        shoot("15_high_scores_after_game")
    }

    /// Renders consecutive 60 Hz frames of Trogg walking right along a flat ledge, with the view held still, in both
    /// pictures (`FrakApp --walkstrip <dir>`): <dir>/hires_NN.png, <dir>/micro_NN.png and <dir>/crop.txt (the crop box
    /// in pixels from the top left, and the ledge's top), for checking that a planted foot doesn't slide.
    static func walkStrip(outputDirectory: String, frames: Int = 12) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audio = AudioEngine()
        audio.masterMuted = true
        let scene = GameScene(renderer: renderer, audio: audio, input: InputManager())
        let points = FrameLayout.logical
        let px = (w: 2048, h: 1664)
        let layout = FrameLayout.fit(points)
        scene.debugSetView(layout.picture.size, pixelHeight: layout.picture.height * 2)
        let frame = FrameData()
        let e = scene.engine
        var info = ""
        for (mode, tag) in [(RenderDisplayMode.modern, "hires"), (.micro, "micro")] {
            scene.displayMode = mode
            scene.startGame()
            e.jumpToStage(3, playingImmediately: true)
            guard let ledge = e.level.platforms.max(by: { ($0.maxX - $0.minX) < ($1.maxX - $1.minX) }) else { return }
            let x0 = ledge.minX + 24
            e.setTestState(pos: Vec2(x0, ledge.topY), facing: .right)
            scene.debugClearEffects()
            let walk = InputState(right: true, moveX: 1)
            scene.debugPump(seconds: 0.25, input: walk)   // into the stride
            let startX = e.trogg.pos.x
            scene.debugCamX = Float(startX + 20)
            let (k, c) = scene.debugViewMapping()
            // A window 100 world units wide and 90 high, from just behind Trogg, standing on the ledge (2 px per point).
            let left = (Float(startX) - 34 - c.x) * k * 2 + Float(px.w) / 2
            let groundUp = Float(WorldConfig.worldHeight - ledge.topY)
            let top = Float(1536) / 2 - (groundUp + 78 - c.y) * k * 2
            let ground = Float(1536) / 2 - (groundUp - c.y) * k * 2
            info += "\(tag) \(Int(left)) \(Int(top)) \(Int(100 * k * 2)) \(Int(96 * k * 2)) \(Int(ground))\n"
            for i in 0 ..< frames {
                scene.debugPump(seconds: 1.0 / 60.0, input: walk)
                scene.debugClearEffects()
                scene.buildFrame(frame)
                frame.picturePx = layout.picturePixels(viewSize: points, targetWidth: px.w, targetHeight: px.h)
                write(renderer: renderer, device: device, frame: frame, w: px.w, h: px.h,
                      to: dir.appendingPathComponent(String(format: "%@_%02d.png", tag, i)))
            }
            // Each walking frame on its own, with Trogg standing still, for measuring where the feet are.
            for f in 0 ..< (mode == .micro ? 4 : 8) {
                scene.debugWalkFrame = f
                scene.buildFrame(frame)
                frame.picturePx = layout.picturePixels(viewSize: points, targetWidth: px.w, targetHeight: px.h)
                write(renderer: renderer, device: device, frame: frame, w: px.w, h: px.h,
                      to: dir.appendingPathComponent(String(format: "art_%@_%d.png", tag, f)))
            }
            scene.debugWalkFrame = nil
            scene.debugCamX = nil
        }
        try? info.write(to: dir.appendingPathComponent("crop.txt"), atomically: true, encoding: .utf8)
    }

    private static func write(renderer: Renderer, device: MTLDevice, frame: FrameData, w: Int, h: Int, to url: URL) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: renderer.outputFormat, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: d), let cb = renderer.queue.makeCommandBuffer() else { return }
        renderer.render(frame, to: tex, commandBuffer: cb)
        cb.commit()
        cb.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: info), let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }

    /// Renders consecutive 60 Hz frames of Trogg climbing up a ladder (stage 1), a rope (stage 2) and a chain (stage 3)
    /// in both pictures, with the view held still (`FrakApp --climbstrip <dir>`): <dir>/<picture>_<stage>_NN.png, each
    /// climbing frame alone as art_<picture>_<stage>_N.png, and the crop boxes in <dir>/crop.txt.
    static func climbStrip(outputDirectory: String, frames: Int = 12) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let audio = AudioEngine()
        audio.masterMuted = true
        let scene = GameScene(renderer: renderer, audio: audio, input: InputManager())
        let points = FrameLayout.logical
        let px = (w: 2048, h: 1664)
        let layout = FrameLayout.fit(points)
        scene.debugSetView(layout.picture.size, pixelHeight: layout.picture.height * 2)
        let frame = FrameData()
        let e = scene.engine
        var info = ""
        func shoot(_ name: String) {
            scene.buildFrame(frame)
            frame.picturePx = layout.picturePixels(viewSize: points, targetWidth: px.w, targetHeight: px.h)
            write(renderer: renderer, device: device, frame: frame, w: px.w, h: px.h, to: dir.appendingPathComponent(name + ".png"))
        }
        for (mode, pic) in [(RenderDisplayMode.modern, "hires"), (.micro, "micro")] {
            scene.displayMode = mode
            for stage in 1 ... 3 {
                let tag = "\(pic)_\(stage)"
                scene.startGame()
                e.jumpToStage(stage, playingImmediately: true)
                // The longest climbable on the stage, from a little above its foot.
                guard let c = e.level.climbables.max(by: { ($0.bottomY - $0.climbTopY) < ($1.bottomY - $1.climbTopY) }) else { continue }
                e.setTestState(pos: Vec2(c.centerX, c.bottomY - 4), facing: .right, onGround: false, onLadder: true)
                scene.debugClearEffects()
                let up = InputState(up: true)
                scene.debugPump(seconds: 0.15, input: up)
                let startY = e.trogg.pos.y
                scene.debugCamX = Float(c.centerX)
                let (k, cen) = scene.debugViewMapping()
                // A window 70 world units wide and 130 high round the climber's path (2 px per point).
                let left = (Float(c.centerX) - 35 - cen.x) * k * 2 + Float(px.w) / 2
                let feetUp = Float(WorldConfig.worldHeight - startY)
                let top = Float(1536) / 2 - (feetUp + 110 - cen.y) * k * 2
                info += "\(tag) \(Int(left)) \(Int(top)) \(Int(70 * k * 2)) \(Int(130 * k * 2)) -1\n"
                for i in 0 ..< frames {
                    scene.debugPump(seconds: 1.0 / 60.0, input: up)
                    scene.debugClearEffects()
                    shoot(String(format: "%@_%02d", tag, i))
                    info += "# \(tag) tick \(i) y \(String(format: "%.1f", e.trogg.pos.y)) frame \(scene.debugClimbFrameNow())\n"
                }
                for f in 0 ..< (mode == .micro ? 2 : 4) {
                    scene.debugClimbFrame = f
                    shoot("art_\(tag)_\(f)")
                }
                scene.debugClimbFrame = nil
                scene.debugCamX = nil
            }
        }
        try? info.write(to: dir.appendingPathComponent("crop.txt"), atomically: true, encoding: .utf8)
        // The climbing frames and the climbables as they sit in the atlas (the whole sprite is the drawn quad).
        let atlas = renderer.atlas
        for name in ["troggClimb0", "troggClimb1", "troggClimb2", "troggClimb3", "ladderWood", "ladderRope", "ladderChainMid", "ladderChainTop",
                     "bbc_troggClimb0", "bbc_troggClimb1", "bbc_ladderWood", "bbc_ladderRope", "bbc_ladderChainMid",
                     "bbc_ladderChainTop"] {
            let uv = atlas.rect(name).uv
            let x0 = Int((uv.x * Float(atlas.width)).rounded()), y0 = Int((uv.y * Float(atlas.height)).rounded())
            let x1 = Int((uv.z * Float(atlas.width)).rounded()), y1 = Int((uv.w * Float(atlas.height)).rounded())
            let w = x1 - x0, h = y1 - y0
            guard w > 0, h > 0 else { continue }
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            for y in 0 ..< h {
                for x in 0 ..< w * 4 { bytes[y * w * 4 + x] = atlas.pixels[((y0 + y) * atlas.width) * 4 + x0 * 4 + x] }
            }
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let img = ctx.makeImage(),
                  let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent("sprite_\(name).png") as CFURL,
                                                             UTType.png.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
