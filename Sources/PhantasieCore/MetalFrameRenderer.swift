import Foundation
import Metal
import CoreVideo

final class MetalFrameRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private var titles: MTLTexture?
    private var cache: CVMetalTextureCache!
    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw PhantasieError.message("A Metal-capable Mac is required.")
        }
        self.device = device; self.queue = queue
        let url = PhantasieResources.bundle.url(forResource: "LivingLight", withExtension: "metal")!
        let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        guard let function = library.makeFunction(name: "livingLight") else { throw PhantasieError.message("Metal shader is missing.") }
        pipeline = try device.makeComputePipelineState(function: function)
        guard CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess else {
            throw PhantasieError.message("Could not create the GPU texture cache.")
        }
    }
    func configureTitles(_ credits: SongCredits, cover: CoverArt? = nil, width: Int, height: Int) throws {
        titles = try TitleTexture.make(credits: credits, cover: cover, width: width, height: height, device: device)
    }
    func render(into buffer: CVPixelBuffer, time: Double, features: MusicalFeatures, seed: UInt32, labelOpacity: Float = 0, direction: VisualDirection = .neutral) throws {
        var wrapper: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &wrapper)
        guard status == kCVReturnSuccess, let wrapper, let texture = CVMetalTextureGetTexture(wrapper),
              let command = queue.makeCommandBuffer() else {
            throw PhantasieError.message("Could not allocate a GPU frame.")
        }
        try encode(into: texture, commandBuffer: command, time: time, features: features, seed: seed, labelOpacity: labelOpacity, direction: direction)
        command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
    }
    func render(into buffer: CVPixelBuffer, time: Double, frame: FrameInputs, seed: UInt32) throws {
        try render(into: buffer, time: time, features: frame.features, seed: seed, labelOpacity: frame.labelOpacity, direction: frame.direction)
    }
    /// Encodes one frame into `texture` without committing, so a caller can present it on screen.
    func encode(into texture: MTLTexture, commandBuffer: MTLCommandBuffer, time: Double, features: MusicalFeatures, seed: UInt32, labelOpacity: Float = 0, direction: VisualDirection = .neutral) throws {
        if titles == nil { titles = try TitleTexture.make(credits: nil, width: 1, height: 1, device: device) }
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { throw PhantasieError.message("Could not allocate a GPU frame.") }
        let parameters = [SIMD4<Float>(Float(time), features.energy, Float(seed % 10000) / 1000, features.motion),
            SIMD4<Float>(features.bass, features.mids, features.treble, features.onset),
            SIMD4<Float>(features.width, features.beat, features.vocal, labelOpacity),
            SIMD4<Float>(direction.scale, direction.rotation, direction.spread, direction.curvature),
            SIMD4<Float>(direction.hue, direction.centerX, direction.centerY, direction.closure),
            SIMD4<Float>(direction.emergence, direction.detail, 0, 0)]
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(texture, index: 0)
        encoder.setTexture(titles, index: 1)
        parameters.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        encoder.dispatchThreads(MTLSize(width: texture.width, height: texture.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
    }
}
