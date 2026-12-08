import Foundation
import Metal

let path = CommandLine.arguments[1]
let shader = try String(contentsOfFile: path, encoding: .utf8) + """
\nkernel void flickerProbe(device float* samples [[buffer(0)]], uint index [[thread_position_in_grid]]) {
    uint fixture = index / 3600;
    float t = float(index % 3600) / 60.0;
    float seed = fixture % 2 == 0 ? 0.261 : 0.729;
    samples[index] = streetNeonLevel(t, seed, float(fixture / 2));
}
"""
let device = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(source: shader, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "flickerProbe")!)
let frameCount = 3600
let count = 10 * frameCount
let result = device.makeBuffer(length: count * MemoryLayout<Float>.stride, options: .storageModeShared)!
let queue = device.makeCommandQueue()!
let buffer = queue.makeCommandBuffer()!
let encoder = buffer.makeComputeCommandEncoder()!
encoder.setComputePipelineState(pipeline)
encoder.setBuffer(result, offset: 0, index: 0)
encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                        threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
encoder.endEncoding()
buffer.commit()
buffer.waitUntilCompleted()
precondition(buffer.error == nil)
let data = UnsafeBufferPointer(start: result.contents().bindMemory(to: Float.self, capacity: count), count: count)
let expected: [ClosedRange<Float>] = [1...1, 0.46...0.49, 0.66...0.69, 0.69...0.72, 0...0.01]
for profile in 0..<5 {
    let a = Array(data[(profile * 2 * frameCount)..<((profile * 2 + 1) * frameCount)])
    let b = Array(data[((profile * 2 + 1) * frameCount)..<((profile * 2 + 2) * frameCount)])
    precondition(expected[profile].contains(a.min()!))
    precondition(zip(a, a.dropFirst()).allSatisfy { abs($0 - $1) < 0.23 })
    precondition(profile == 0 ? a == b : a != b)
    print("PROFILE \(profile): min \(a.min()!), max \(a.max()!), frames in range \(a.count)")
}
