import Foundation
import Metal

// Standalone adapter. Raw Float32 height in, RGBA8 tangent normals out.
// Device selection, shader compilation, I/O and GPU work are measured separately.
let shader = """
#include <metal_stdlib>
using namespace metal;
kernel void normals(device const float *h [[buffer(0)]],device uchar4 *out [[buffer(1)]],
                    constant uint &n [[buffer(2)]],constant float &sign [[buffer(3)]],
                    constant float &tile [[buffer(4)]],uint2 p [[thread_position_in_grid]]) {
    uint i = p.y * n + p.x;
    float dx = h[p.y*n+(p.x+1)%n] - h[p.y*n+(p.x+n-1)%n];
    float dy = h[((p.y+1)%n)*n+p.x] - h[((p.y+n-1)%n)*n+p.x];
    float3 normal = normalize(float3(-dx*float(n)*0.008f/tile,sign*dy*float(n)*0.008f/tile,1.f));
    out[i] = uchar4(uchar3((0.5f+0.5f*normal)*255.f+0.5f),255);
}
"""
enum Failure: Error { case arguments, unavailable, execution }
func run() throws {
    let args = CommandLine.arguments
    guard args.count == 6, var tile = Float(args[5]), tile > 0, var n = UInt32(args[3]), (32...8192).contains(n) else { throw Failure.arguments }
    let raw = try Data(contentsOf: URL(fileURLWithPath: args[1]), options: .mappedIfSafe)
    guard raw.count == Int(n*n)*4 else { throw Failure.arguments }
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
          let fn = try device.makeLibrary(source: shader,options:nil).makeFunction(name:"normals"),
          let src = raw.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!,length:raw.count,options:.storageModeShared) }),
          let dst = device.makeBuffer(length:raw.count,options:.storageModeShared),
          let cmd = queue.makeCommandBuffer(), let pass = cmd.makeComputeCommandEncoder() else { throw Failure.unavailable }
    let pipeline = try device.makeComputePipelineState(function: fn)
    var direction: Float = args[4] == "dx" ? -1 : 1
    pass.setComputePipelineState(pipeline)
    pass.setBuffer(src,offset:0,index:0)
    pass.setBuffer(dst,offset:0,index:1)
    pass.setBytes(&n,length:4,index:2)
    pass.setBytes(&direction,length:4,index:3)
    pass.setBytes(&tile,length:4,index:4)
    let w = pipeline.threadExecutionWidth
    pass.dispatchThreads(MTLSize(width:Int(n),height:Int(n),depth:1),
                         threadsPerThreadgroup:MTLSize(width:w,height:min(8,pipeline.maxTotalThreadsPerThreadgroup/w),depth:1))
    pass.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    guard cmd.status == .completed else { throw Failure.execution }
    try Data(bytesNoCopy:dst.contents(),count:raw.count,deallocator:.none).write(to:URL(fileURLWithPath:args[2]),options:.withoutOverwriting)
    withExtendedLifetime(dst) {}
    print("{\"gpu_ms\":\((cmd.gpuEndTime-cmd.gpuStartTime)*1000),\"device\":\"\(device.name)\"}")
}
do { try run() } catch { fputs("Metal: \(error)\n", stderr); exit(1) }
