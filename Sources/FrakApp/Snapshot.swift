import AppKit
import FrakCore
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Renders staged verification screenshots headlessly (`FrakApp --snapshot <dir>`).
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
        var points = CGSize(width: 1440, height: 900)
        var px = (w: 1920, h: 1200)
        scene.debugSetView(points, pixelHeight: CGFloat(px.h))
        let frame = FrameData()

        func shoot(_ name: String) {
            scene.buildFrame(frame)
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

        // Title + High Scores
        scene.debugAdvanceTitle(2.0)
        shoot("00_title")
        scene.debugAdvanceTitle(8.0)
        shoot("01_title_scores")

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

        // CRT, Authentic BBC Micro L1/L2/L3 & Pause
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        e.spawnTestHazard(.balloon, pos: Vec2(490.0, 390), vel: Vec2(0, -82))
        e.spawnTestHazard(.dagger, pos: Vec2(280, 190), vel: Vec2(-92, 118))  // top-right -> bottom-left
        e.spawnTestHazard(.dagger, pos: Vec2(430, 190), vel: Vec2(92, 118))   // top-left  -> bottom-right
        scene.debugPump(seconds: 0.08)

        scene.displayMode = .crt
        shoot("10_crt")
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

        scene.displayMode = .modern
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        scene.debugPause()
        shoot("12_pause")

        // Resized smaller 4:3 window (verifies zero clipping of play area and HUD sidebars)
        points = CGSize(width: 900, height: 675)
        px = (w: 1200, h: 900)
        scene.debugSetView(points, pixelHeight: CGFloat(px.h))
        e.jumpToStage(1, playingImmediately: true)
        scene.debugClearEffects()
        e.setTestState(pos: e.level.startPos, facing: .right)
        scene.debugPump(seconds: 0.08)
        shoot("13_resized_small")
    }
}
