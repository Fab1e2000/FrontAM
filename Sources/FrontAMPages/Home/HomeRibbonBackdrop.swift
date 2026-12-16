import Metal
import MetalKit
import SwiftUI
import UIKit

struct HomeRibbonBackdrop: View {
    let action: HomeQuickAction
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let preset = HomeSilkPreset.forAction(action)
        if HomeSilkMetalEngine.shared != nil {
            HomeSilkMetalViewRepresentable(
                preset: preset,
                isActive: isActive && !reduceMotion,
                isReducedMotion: reduceMotion
            )
            .accessibilityHidden(true)
        } else {
            LinearGradient(
                colors: [preset.midSwiftUIColor, preset.veilSwiftUIColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .accessibilityHidden(true)
        }
    }
}

private struct HomeSilkPreset: Equatable {
    let mode: Int32
    let phaseOffset: Double
    let speed: Double
    let amplitude: Float
    let dof: Float
    let saturation: Float
    let crest: SIMD4<Float>
    let mid: SIMD4<Float>
    let deep: SIMD4<Float>
    let highlight: SIMD4<Float>
    let veil: SIMD4<Float>

    var midSwiftUIColor: Color {
        Color(.sRGB, red: Double(mid.x), green: Double(mid.y), blue: Double(mid.z))
    }

    var veilSwiftUIColor: Color {
        Color(.sRGB, red: Double(veil.x), green: Double(veil.y), blue: Double(veil.z))
    }

    var veilUIColor: UIColor {
        UIColor(red: CGFloat(veil.x), green: CGFloat(veil.y), blue: CGFloat(veil.z), alpha: 1)
    }

    private static func rgb(_ r: Float, _ g: Float, _ b: Float) -> SIMD4<Float> {
        SIMD4<Float>(r / 255.0, g / 255.0, b / 255.0, 1.0)
    }

    // 每日推荐 · S3 流风斜绸 · 樱花奶绸
    static let daily = HomeSilkPreset(
        mode: 2,
        phaseOffset: 1.9,
        speed: 0.75,
        amplitude: 0.60,
        dof: 0.30,
        saturation: 0.85,
        crest: rgb(255, 172, 198),     // #FFACC6
        mid: rgb(255, 77, 141),        // #FF4D8D
        deep: rgb(235, 16, 98),        // #EB1062
        highlight: rgb(255, 212, 226), // #FFD4E2
        veil: rgb(250, 139, 176)       // #FA8BB0
    )

    // 风格推荐 · S3 流风斜绸 · 鸢尾丁香纱
    static let hot = HomeSilkPreset(
        mode: 2,
        phaseOffset: 4.3,
        speed: 0.75,
        amplitude: 0.60,
        dof: 0.30,
        saturation: 0.85,
        crest: rgb(191, 168, 255),     // #BFA8FF
        mid: rgb(126, 69, 255),        // #7E45FF
        deep: rgb(73, 12, 245),        // #490CF5
        highlight: rgb(222, 210, 255), // #DED2FF
        veil: rgb(158, 124, 248)       // #9E7CF8
    )

    static func forAction(_ action: HomeQuickAction) -> HomeSilkPreset {
        action == .dailySongs ? .daily : .hot
    }
}

private struct SilkClothUniforms {
    var time: Float
    var aspect: Float
    var amp: Float
    var mode: Int32
    var layer: Float
    var pad0: Float = 0
    var pad1: Float = 0
    var pad2: Float = 0
}

private struct SilkShadeUniforms {
    var params: SIMD4<Float>
    var crest: SIMD4<Float>
    var mid: SIMD4<Float>
    var deep: SIMD4<Float>
    var highlight: SIMD4<Float>
}

private struct SilkBokehUniforms {
    var texel: SIMD2<Float>
    var dir: SIMD2<Float>
    var dof: Float
    var finalPass: Int32
    var pad0: Float = 0
    var pad1: Float = 0
    var veil: SIMD4<Float>
    var highlight: SIMD4<Float>
    var deep: SIMD4<Float>
}

@MainActor
private final class HomeSilkMetalEngine {
    static let shared: HomeSilkMetalEngine? = HomeSilkMetalEngine()
    static let clockStart = Date.now

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let clothPipeline: MTLRenderPipelineState
    let shadePipeline: MTLRenderPipelineState
    let bokehPipeline: MTLRenderPipelineState
    let clothVertexBuffer: MTLBuffer
    let clothIndexBuffer: MTLBuffer
    let indexCount: Int

    private init?() {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue(),
            let library = try? device.makeDefaultLibrary(bundle: .module),
            let clothVS = library.makeFunction(name: "homeSilkClothVertex"),
            let clothFS = library.makeFunction(name: "homeSilkClothFragment"),
            let quadVS = library.makeFunction(name: "homeSilkQuadVertex"),
            let shadeFS = library.makeFunction(name: "homeSilkShadeFragment"),
            let bokehFS = library.makeFunction(name: "homeSilkBokehFragment")
        else {
            return nil
        }

        let clothDesc = MTLRenderPipelineDescriptor()
        clothDesc.vertexFunction = clothVS
        clothDesc.fragmentFunction = clothFS
        if let att = clothDesc.colorAttachments[0] {
            att.pixelFormat = .rgba16Float
            att.isBlendingEnabled = true
            att.rgbBlendOperation = .add
            att.alphaBlendOperation = .add
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = .one
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = .one
        }

        let shadeDesc = MTLRenderPipelineDescriptor()
        shadeDesc.vertexFunction = quadVS
        shadeDesc.fragmentFunction = shadeFS
        shadeDesc.colorAttachments[0].pixelFormat = .rgba8Unorm

        let bokehDesc = MTLRenderPipelineDescriptor()
        bokehDesc.vertexFunction = quadVS
        bokehDesc.fragmentFunction = bokehFS
        bokehDesc.colorAttachments[0].pixelFormat = .bgra8Unorm

        guard
            let clothPipeline = try? device.makeRenderPipelineState(descriptor: clothDesc),
            let shadePipeline = try? device.makeRenderPipelineState(descriptor: shadeDesc),
            let bokehPipeline = try? device.makeRenderPipelineState(descriptor: bokehDesc)
        else {
            return nil
        }

        let gridN = 112
        var vertices: [SIMD2<Float>] = []
        vertices.reserveCapacity((gridN + 1) * (gridN + 1))
        let invN = 1.0 / Float(gridN)
        for j in 0...gridN {
            let v = Float(j) * invN
            for i in 0...gridN {
                vertices.append(SIMD2<Float>(Float(i) * invN, v))
            }
        }

        var indices: [UInt16] = []
        indices.reserveCapacity(gridN * gridN * 6)
        for j in 0..<gridN {
            for i in 0..<gridN {
                let a = UInt16(j * (gridN + 1) + i)
                let b = a + 1
                let c = a + UInt16(gridN + 1)
                let d = c + 1
                indices.append(a)
                indices.append(b)
                indices.append(c)
                indices.append(b)
                indices.append(d)
                indices.append(c)
            }
        }

        guard
            let vbo = device.makeBuffer(
                bytes: vertices,
                length: vertices.count * MemoryLayout<SIMD2<Float>>.stride,
                options: .storageModeShared
            ),
            let ibo = device.makeBuffer(
                bytes: indices,
                length: indices.count * MemoryLayout<UInt16>.stride,
                options: .storageModeShared
            )
        else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.clothPipeline = clothPipeline
        self.shadePipeline = shadePipeline
        self.bokehPipeline = bokehPipeline
        self.clothVertexBuffer = vbo
        self.clothIndexBuffer = ibo
        self.indexCount = indices.count
    }
}

private struct HomeSilkMetalViewRepresentable: UIViewRepresentable {
    let preset: HomeSilkPreset
    let isActive: Bool
    let isReducedMotion: Bool

    func makeUIView(context: Context) -> HomeSilkMTKView {
        HomeSilkMTKView(preset: preset, isActive: isActive, isReducedMotion: isReducedMotion)
    }

    func updateUIView(_ view: HomeSilkMTKView, context: Context) {
        view.apply(preset: preset, isActive: isActive, isReducedMotion: isReducedMotion)
    }
}

@MainActor
private final class HomeSilkMTKView: MTKView, MTKViewDelegate {
    private let engine: HomeSilkMetalEngine?
    private var preset: HomeSilkPreset
    private var isReducedMotion: Bool
    private var accumTex: MTLTexture?
    private var shadedTex: MTLTexture?
    private var blurHTex: MTLTexture?
    private var targetWidth = 0
    private var targetHeight = 0
    private var hasDrawnFrame = false
    private var lastDrawnDrawableSize: CGSize = .zero
    private var needsStaticRedraw = false
    private var staticDrawScheduled = false
    private var activeObserver: (any NSObjectProtocol)?

    private var canSubmitDrawNow: Bool {
        window != nil && UIApplication.shared.applicationState == .active && bounds.width > 1 && bounds.height > 1
    }

    init(preset: HomeSilkPreset, isActive: Bool, isReducedMotion: Bool) {
        self.engine = HomeSilkMetalEngine.shared
        self.preset = preset
        self.isReducedMotion = isReducedMotion
        super.init(frame: .zero, device: engine?.device)
        isOpaque = true
        backgroundColor = preset.veilUIColor
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = false
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        contentScaleFactor = 2.0
        preferredFramesPerSecond = 60
        isUserInteractionEnabled = false
        clearColor = MTLClearColor(
            red: Double(preset.veil.x),
            green: Double(preset.veil.y),
            blue: Double(preset.veil.z),
            alpha: 1
        )
        delegate = self
        isPaused = !isActive
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.needsStaticRedraw || !self.hasDrawnFrame else { return }
                self.scheduleStaticDrawIfNeeded()
            }
        }
    }

    isolated deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func apply(preset: HomeSilkPreset, isActive: Bool, isReducedMotion: Bool) {
        let needsRedraw = self.preset != preset || self.isReducedMotion != isReducedMotion
        self.preset = preset
        self.isReducedMotion = isReducedMotion
        backgroundColor = preset.veilUIColor
        clearColor = MTLClearColor(
            red: Double(preset.veil.x),
            green: Double(preset.veil.y),
            blue: Double(preset.veil.z),
            alpha: 1
        )
        let shouldPause = !isActive
        if isPaused != shouldPause {
            isPaused = shouldPause
        }
        if needsRedraw || !hasDrawnFrame {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        } else if !shouldPause && needsStaticRedraw {
            needsStaticRedraw = false
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        if !hasDrawnFrame || lastDrawnDrawableSize != drawableSize {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !hasDrawnFrame || needsStaticRedraw {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    private func scheduleStaticDrawIfNeeded() {
        guard isPaused, needsStaticRedraw, canSubmitDrawNow, !staticDrawScheduled else { return }
        staticDrawScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.staticDrawScheduled = false
            guard self.isPaused, self.needsStaticRedraw, self.canSubmitDrawNow else { return }
            self.draw()
        }
    }

    private func ensureOffscreenTextures(drawableSize: CGSize) -> Bool {
        guard let device = engine?.device else { return false }
        let dw = max(1, Int(drawableSize.width.rounded()))
        let dh = max(1, Int(drawableSize.height.rounded()))
        let maxSide = 540.0
        let scale = min(1.0, maxSide / Double(max(dw, dh)))
        let w = max(64, Int((Double(dw) * scale).rounded()))
        let h = max(64, Int((Double(dh) * scale).rounded()))

        if w == targetWidth, h == targetHeight, accumTex != nil, shadedTex != nil, blurHTex != nil {
            return true
        }

        func makeTex(_ format: MTLPixelFormat) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format,
                width: w,
                height: h,
                mipmapped: false
            )
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .private
            return device.makeTexture(descriptor: desc)
        }

        guard
            let accum = makeTex(.rgba16Float),
            let shaded = makeTex(.rgba8Unorm),
            let blurH = makeTex(.bgra8Unorm)
        else {
            return false
        }

        accumTex = accum
        shadedTex = shaded
        blurHTex = blurH
        targetWidth = w
        targetHeight = h
        return true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        if !hasDrawnFrame || lastDrawnDrawableSize != size {
            needsStaticRedraw = true
            scheduleStaticDrawIfNeeded()
        }
    }

    func draw(in view: MTKView) {
        guard
            window != nil,
            UIApplication.shared.applicationState != .background,
            let engine,
            drawableSize.width > 1,
            drawableSize.height > 1,
            ensureOffscreenTextures(drawableSize: drawableSize),
            let accumTex,
            let shadedTex,
            let blurHTex,
            let drawable = currentDrawable,
            let finalPassDesc = currentRenderPassDescriptor,
            let cmd = engine.commandQueue.makeCommandBuffer()
        else {
            return
        }

        let elapsed = isReducedMotion ? 0.0 : max(0.0, Date.now.timeIntervalSince(HomeSilkMetalEngine.clockStart))
        let simTime = Float(preset.phaseOffset + elapsed * preset.speed)
        let aspect = Float(drawableSize.width / max(drawableSize.height, 1.0))

        // Pass 1: Additive 3D multi-layer translucent silk optical thickness accumulation
        let pass1 = MTLRenderPassDescriptor()
        pass1.colorAttachments[0].texture = accumTex
        pass1.colorAttachments[0].loadAction = .clear
        pass1.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass1.colorAttachments[0].storeAction = .store

        if let enc1 = cmd.makeRenderCommandEncoder(descriptor: pass1) {
            enc1.setRenderPipelineState(engine.clothPipeline)
            enc1.setVertexBuffer(engine.clothVertexBuffer, offset: 0, index: 0)

            var u0 = SilkClothUniforms(
                time: simTime,
                aspect: aspect,
                amp: preset.amplitude,
                mode: preset.mode,
                layer: 0.0
            )
            enc1.setVertexBytes(&u0, length: MemoryLayout<SilkClothUniforms>.stride, index: 1)
            enc1.setFragmentBytes(&u0, length: MemoryLayout<SilkClothUniforms>.stride, index: 1)
            enc1.drawIndexedPrimitives(
                type: .triangle,
                indexCount: engine.indexCount,
                indexType: .uint16,
                indexBuffer: engine.clothIndexBuffer,
                indexBufferOffset: 0
            )

            var u1 = u0
            u1.layer = 1.0
            enc1.setVertexBytes(&u1, length: MemoryLayout<SilkClothUniforms>.stride, index: 1)
            enc1.setFragmentBytes(&u1, length: MemoryLayout<SilkClothUniforms>.stride, index: 1)
            enc1.drawIndexedPrimitives(
                type: .triangle,
                indexCount: engine.indexCount,
                indexType: .uint16,
                indexBuffer: engine.clothIndexBuffer,
                indexBufferOffset: 0
            )
            enc1.endEncoding()
        }

        // Pass 2: Beer-Lambert backlit silk color grading
        let pass2 = MTLRenderPassDescriptor()
        pass2.colorAttachments[0].texture = shadedTex
        pass2.colorAttachments[0].loadAction = .dontCare
        pass2.colorAttachments[0].storeAction = .store

        if let enc2 = cmd.makeRenderCommandEncoder(descriptor: pass2) {
            enc2.setRenderPipelineState(engine.shadePipeline)
            enc2.setFragmentTexture(accumTex, index: 0)
            var shadeU = SilkShadeUniforms(
                params: SIMD4<Float>(preset.saturation, 0, 0, 0),
                crest: preset.crest,
                mid: preset.mid,
                deep: preset.deep,
                highlight: preset.highlight
            )
            enc2.setFragmentBytes(&shadeU, length: MemoryLayout<SilkShadeUniforms>.stride, index: 0)
            enc2.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc2.endEncoding()
        }

        // Resolution-independent texel step matching the 480px reference studio canvas
        let normTexel = SIMD2<Float>(1.0 / 480.0, aspect / 480.0)

        // Pass 3A: Horizontal macro optical bokeh
        let pass3A = MTLRenderPassDescriptor()
        pass3A.colorAttachments[0].texture = blurHTex
        pass3A.colorAttachments[0].loadAction = .dontCare
        pass3A.colorAttachments[0].storeAction = .store

        var bokehU = SilkBokehUniforms(
            texel: normTexel,
            dir: SIMD2<Float>(1.0, 0.0),
            dof: preset.dof,
            finalPass: 0,
            veil: preset.veil,
            highlight: preset.highlight,
            deep: preset.deep
        )

        if let enc3A = cmd.makeRenderCommandEncoder(descriptor: pass3A) {
            enc3A.setRenderPipelineState(engine.bokehPipeline)
            enc3A.setFragmentTexture(shadedTex, index: 0)
            enc3A.setFragmentBytes(&bokehU, length: MemoryLayout<SilkBokehUniforms>.stride, index: 0)
            enc3A.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc3A.endEncoding()
        }

        // Pass 3B: Vertical macro optical bokeh + dreamy lower veil to drawable
        finalPassDesc.colorAttachments[0].loadAction = .dontCare
        bokehU.dir = SIMD2<Float>(0.0, 1.0)
        bokehU.finalPass = 1

        if let enc3B = cmd.makeRenderCommandEncoder(descriptor: finalPassDesc) {
            enc3B.setRenderPipelineState(engine.bokehPipeline)
            enc3B.setFragmentTexture(blurHTex, index: 0)
            enc3B.setFragmentBytes(&bokehU, length: MemoryLayout<SilkBokehUniforms>.stride, index: 0)
            enc3B.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc3B.endEncoding()
        }

        cmd.present(drawable)
        cmd.commit()
        hasDrawnFrame = true
        lastDrawnDrawableSize = drawableSize
        needsStaticRedraw = false
    }
}
