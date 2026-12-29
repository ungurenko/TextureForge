import Foundation
import Metal
import zlib

private enum MapError: Error {
    case unavailable, invalidPacking, tooLarge, compression(Int32), execution
}

private struct MapPlane {
    let name: String
    let bytes: Int
    let offset: Int

    // Compress directly into the final IDAT payload. The GPU has already
    // inserted all filter bytes and converted the height plane to big endian.
    func encode(_ source: MTLBuffer, n: Int, out: URL) throws {
        let count = n * (1 + n * bytes)
        let raw = source.contents().advanced(by: offset).assumingMemoryBound(to: UInt8.self)
        var capacity = compressBound(uLong(count))
        var png = Data(count: 57 + Int(capacity))
        try png.withUnsafeMutableBytes { (storage: UnsafeMutableRawBufferPointer) in
            let dst = storage.baseAddress!.assumingMemoryBound(to: UInt8.self)
            func word(_ i: Int, _ x: UInt32) {
                storage.storeBytes(of: x.bigEndian, toByteOffset: i, as: UInt32.self)
            }
            func checksum(_ i: Int, _ length: Int) {
                word(i + length, UInt32(truncatingIfNeeded: crc32(0, dst + i, uInt(length))))
            }
            word(0,0x89504e47)
            word(4,0x0d0a1a0a)
            word(8,13)
            word(12,0x49484452) // IHDR
            word(16,UInt32(n))
            word(20,UInt32(n))
            dst[24] = bytes == 2 ? 16 : 8
            dst[25] = bytes == 4 ? 6 : bytes == 3 ? 2 : 0
            checksum(12,17)
            let status = compress2(dst + 41, &capacity, raw, uLong(count), Z_BEST_SPEED)
            guard status == Z_OK else { throw MapError.compression(status) }
            word(33,UInt32(capacity))
            word(37,0x49444154) // IDAT
            checksum(37,4 + Int(capacity))
            let end = 45 + Int(capacity)
            word(end,0)
            word(end + 4,0x49454e44) // IEND
            checksum(end + 4,4)
        }
        png.count = 57 + Int(capacity)
        try png.write(to: out.appendingPathComponent(name + ".png"), options: .withoutOverwriting)
    }
}

private struct MapRange {
    var minH, maxH, minR, maxR: Float
    var invalid: UInt32
}

private func saveRanges(_ ranges: MTLBuffer, count: Int, out: URL) throws {
    let blocks = ranges.contents().assumingMemoryBound(to: MapRange.self)
    var total = MapRange(minH:1,maxH:0,minR:1,maxR:0,invalid:0)
    for i in 0..<count {
        let block = blocks[i]
        total.minH = min(total.minH, block.minH)
        total.maxH = max(total.maxH, block.maxH)
        total.minR = min(total.minR, block.minR)
        total.maxR = max(total.maxR, block.maxR)
        total.invalid += block.invalid
    }
    let report: [String:Any] = ["nonfinite":total.invalid, "height_min":total.minH,
        "height_max":total.maxH, "roughness_min":total.minR, "roughness_max":total.maxR]
    try JSONSerialization.data(withJSONObject: report, options: .sortedKeys)
        .write(to: out.appendingPathComponent(".stats"), options: .withoutOverwriting)
}

// Concurrent encoders report their first failure after all writers have joined.
private final class MapErrors: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var first: Error?
    func record(_ error: Error) {
        lock.lock()
        if first == nil { first = error }
        lock.unlock()
    }
}

func exportMaps(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary,
                surface: MTLBuffer, params: MTLBuffer, n: Int, fast: Bool,
                target: String, pack: [String], out: URL, strip: Int,
                raster: (Int, Int) throws -> Void) throws -> Double {
    let names = ["basecolor","normal","roughness","metallic","height","ao","emission",
                 "opacity","metallic_smoothness","smoothness","cavity","curvature",
                 "mask","thickness","subsurface","anisotropy","preview","packed"]
    let bytes = [4,3,1,1,2,1,3,1,4,1,1,1,1,1,1,1,4,4]
    var active = [MapPlane]()
    var plan = [UInt32](repeating: .max, count: names.count)
    var length = 0
    for i in names.indices {
        if i == 17 {
            if pack.isEmpty { continue }
        } else {
            if target.hasPrefix("|") && !target.contains("|\(names[i])|") { continue }
            if target == "unity" && i > 8 && i != 16 { continue }
            if target == "blender" && (i == 8 || i == 9) { continue }
            if fast && ![0,1,2,3,6,16].contains(i) { continue }
        }
        plan[i] = UInt32(length)
        active.append(MapPlane(name:names[i],bytes:bytes[i],offset:length))
        length += n * (1 + n * bytes[i])
    }
    let channels = ["metallic","roughness","smoothness","height","mask","opacity","one","zero"]
    guard pack.isEmpty || pack.count == 4 else { throw MapError.invalidPacking }
    for channel in pack.isEmpty ? Array(repeating:"zero",count:4) : pack {
        guard let i = channels.firstIndex(of:channel) else { throw MapError.invalidPacking }
        plan.append(UInt32(i))
    }
    plan.append(fast ? 0 : 1)
    let state = try pipeline("tfMaps")
    let width = state.threadExecutionWidth
    let groups = (n + width - 2) / (width - 1)
    guard length <= device.maxBufferLength,
          let scan = device.makeBuffer(length:length, options:.storageModeShared),
          let base = device.makeBuffer(length:fast ? 4 : n*n*4, options:.storageModeShared),
          let ranges = device.makeBuffer(length:fast ? 4 : groups*n*MemoryLayout<MapRange>.stride,
                                         options:.storageModeShared) else { throw MapError.tooLarge }
    var elapsed = 0.0
    for start in stride(from:0,to:n,by:strip) {
        let rows = min(strip,n-start)
        try raster(start,rows)
        guard let command = queue.makeCommandBuffer(),
              let pass = command.makeComputeCommandEncoder() else { throw MapError.unavailable }
        pass.label = "TextureForge map synthesis and PNG predictors"
        pass.setComputePipelineState(state)
        pass.setBuffer(surface,offset:0,index:0)
        pass.setBuffer(params,offset:0,index:1)
        plan.withUnsafeBytes { pass.setBytes($0.baseAddress!,length:$0.count,index:2) }
        pass.setBuffer(scan,offset:0,index:3)
        pass.setBuffer(base,offset:0,index:4)
        pass.setBuffer(ranges,offset:0,index:5)
        var first = UInt32(start)
        pass.setBytes(&first,length:4,index:6)
        pass.dispatchThreads(MTLSize(width:groups*width,height:rows,depth:1),
                             threadsPerThreadgroup:MTLSize(width:width,height:min(8,state.maxTotalThreadsPerThreadgroup/width),depth:1))
        pass.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { throw command.error ?? MapError.execution }
        elapsed += 1000*(command.gpuEndTime-command.gpuStartTime)
    }
    checkParent()
    let failures = MapErrors()
    let planes = active.sorted { $0.bytes > $1.bytes }
    DispatchQueue.concurrentPerform(iterations: planes.count + (fast ? 0 : 1)) { index in
        do {
            if index < planes.count {
                try planes[index].encode(scan,n:n,out:out)
            } else {
                try saveRanges(ranges,count:groups*n,out:out)
                try Data(bytesNoCopy:base.contents(),count:n*n*4,deallocator:.none)
                    .write(to:out.appendingPathComponent(".base-rgba"),options:.withoutOverwriting)
                withExtendedLifetime(base) {}
            }
        } catch { failures.record(error) }
    }
    if let error = failures.first { throw error }
    return elapsed
}
