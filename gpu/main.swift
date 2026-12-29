import Foundation
import Metal

enum Failure: Error { case arguments, config, allocation, pipeline(String), execution }
let args = CommandLine.arguments
let parent = getppid()
func checkParent() {
    if getppid() != parent || parent == 1 { exit(130) }
}
let device: MTLDevice = {
    if let d = MTLCreateSystemDefaultDevice() { return d }
    FileHandle.standardError.write(Data("No Metal device available\n".utf8))
    exit(3)
}()
let queue: MTLCommandQueue = {
    if let q = device.makeCommandQueue() { return q }
    exit(3)
}()
let options = MTLCompileOptions()
options.mathMode = .safe
options.mathFloatingPointFunctions = .precise
var library: MTLLibrary!
var states = [String: MTLComputePipelineState]()
func pipeline(_ name: String) throws -> MTLComputePipelineState {
    if let state = states[name] { return state }
    guard let function = library.makeFunction(name:name) else { throw Failure.pipeline(name) }
    let state = try device.makeComputePipelineState(function:function)
    states[name] = state
    return state
}

func buffer(_ size: Int) throws -> MTLBuffer {
    guard size > 0, size <= device.maxBufferLength,
          let b = device.makeBuffer(length:size, options:.storageModeShared) else { throw Failure.allocation }
    return b
}
func copyPlane(_ file: URL, _ bytes: Int, _ b: MTLBuffer, _ offset: Int = 0) throws {
    let data = try Data(contentsOf:file,options:.mappedIfSafe)
    guard data.count == bytes && offset + bytes <= b.length else { throw Failure.config }
    data.copyBytes(to:b.contents().advanced(by:offset).assumingMemoryBound(to:UInt8.self),count:bytes)
}
func dispatch(_ name:String, _ size:Int, _ buffers:[MTLBuffer], rows:Int? = nil) throws -> Double {
    checkParent()
    let state = try pipeline(name)
    guard let cmd = queue.makeCommandBuffer(), let pass = cmd.makeComputeCommandEncoder() else { throw Failure.execution }
    pass.label = name
    pass.setComputePipelineState(state)
    for (i,b) in buffers.enumerated() { pass.setBuffer(b,offset:0,index:i) }
    let w = state.threadExecutionWidth
    let h = min(8,state.maxTotalThreadsPerThreadgroup/w)
    pass.dispatchThreads(MTLSize(width:size,height:rows ?? size,depth:1),threadsPerThreadgroup:MTLSize(width:w,height:h,depth:1))
    pass.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    guard cmd.status == .completed else { throw cmd.error ?? Failure.execution }
    checkParent()
    return 1000*(cmd.gpuEndTime-cmd.gpuStartTime)
}

func metrics(_ dir: URL, _ times: [String:Double]) throws {
    var report: [String:Any] = times
    report["backend"] = "metal"
    report["device"] = device.name
    report["gpu_ms"] = times.values.reduce(0,+)
    var usage = rusage_info_v4()
    let status = withUnsafeMutablePointer(to:&usage) { p in
        proc_pid_rusage(getpid(),RUSAGE_INFO_V4,UnsafeMutableRawPointer(p).assumingMemoryBound(to:rusage_info_t?.self))
    }
    if status == 0 { report["helper_peak_bytes"] = usage.ri_lifetime_max_phys_footprint }
    report["allocated_bytes"] = device.currentAllocatedSize
    try JSONSerialization.data(withJSONObject:report,options:.sortedKeys)
        .write(to:dir.appendingPathComponent("metal.json"),options:.withoutOverwriting)
}

func render(_ out: URL) throws {
    guard args.count == 10, let first = Int(args[3]), let count = Int(args[4]), let total = Int(args[5]),
          (1...1000).contains(total), (0..<total).contains(first), (1...total-first).contains(count)
    else { throw Failure.arguments }
    let fast = args[6] == "fast", target = args[7], pack = args[8].split(separator:",").map(String.init)
    let tmp = out.appendingPathComponent(".writing")
    let data = try Data(contentsOf:tmp.appendingPathComponent("params"))
    guard data.count >= 112 else { throw Failure.config }
    func word(_ i:Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset:i*4,as:UInt32.self)) } }
    let n = word(0), seed = word(1), layers = word(14), nodes = word(15)
    let geo = word(16), face = word(17), flags = word(18)
    guard (32...8192).contains(n), layers <= 64, nodes <= 64, geo <= 1, face <= 511, flags <= 63,
          data.count == 112 + 48*layers + 24*nodes, seed+count <= Int(UInt32.max) else { throw Failure.config }
    let dummy = try buffer(64)
    func config(_ offset:Int, _ length:Int) throws -> MTLBuffer {
        if length == 0 { return dummy }
        let b = try buffer(length)
        data.copyBytes(to:b.contents().assumingMemoryBound(to:UInt8.self),from:offset..<offset+length)
        return b
    }
    let params = try config(0,112)
    let strip = min(n,512)
    let surface = try buffer(n*(strip+2)*64)
    var inputs = [params,try config(112,48*layers),try config(112+48*layers,24*nodes),surface]
    let bytes = n*n*4
    for (j,name) in ["rgba","height","rough","mask","geo","face"].enumerated() {
        let bits = j == 5 ? face : j == 4 ? geo*15 : (flags >> j)&1
        if bits == 0 { inputs.append(dummy); continue }
        let planes = j == 5 ? 9 : j == 4 ? 4 : 1
        let b = try buffer(bytes*planes)
        for k in 0..<planes where bits & (1<<k) != 0 {
            try copyPlane(tmp.appendingPathComponent(planes==1 ? name : name+String(k)),bytes,b,k*bytes)
        }
        inputs.append(b)
    }
    let origin = try buffer(4)
    inputs.append(origin)
    if flags & 16 != 0 {
        guard nodes > 0 && bytes*nodes <= 268435456 else { throw Failure.config }
        let cached = try buffer(bytes*nodes)
        for k in 0..<nodes { try copyPlane(tmp.appendingPathComponent("node"+String(k)),bytes,cached,k*bytes) }
        inputs.append(cached)
    } else { inputs.append(dummy) }
    if flags & 32 != 0 {
        guard count == 1 else { throw Failure.config }
        let fibres = try buffer(bytes*4)
        try copyPlane(tmp.appendingPathComponent("fibres"),bytes*4,fibres)
        inputs.append(fibres)
    } else { inputs.append(dummy) }
    _ = try pipeline("tfMaps")
    _ = try pipeline("tfRaster")
    for j in 0..<count {
        try autoreleasepool {
            let dir = total == 1 ? out : out.appendingPathComponent(String(first+j))
            if total > 1 { try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false) }
            params.contents().storeBytes(of:UInt32(seed+j),toByteOffset:4,as:UInt32.self)
            var raster = 0.0
            let maps = try exportMaps(device:device,queue:queue,library:library,surface:surface,params:params,
                                      n:n,fast:fast,target:target,pack:pack,out:dir,strip:strip) { start,rows in
                origin.contents().storeBytes(of:UInt32(start),as:UInt32.self)
                raster += try dispatch("tfRaster",n,inputs,rows:rows+2)
            }
            try metrics(dir,["raster_ms":raster,"maps_ms":maps])
            if args[9] == "benchmark" {
                try Data(String(Int(raster*1e6)).utf8).write(to:dir.appendingPathComponent("raster-ns.txt"),options:.withoutOverwriting)
            }
        }
    }
}

func filter(_ out: URL) throws {
    guard args.count == 9, let n = Int(args[3]), (32...8192).contains(n),
          let op = ["none","seamless","stylize","blur","horizontal","erode","dilate","edges","distance"].firstIndex(of:args[4]) else { throw Failure.arguments }
    let settings = args[5...8].compactMap { Float($0) }
    guard settings.count == 4 else { throw Failure.arguments }
    let tmp = out.appendingPathComponent(".writing")
    let size = n*n*4
    var a = try buffer(size), b = try buffer(size)
    try copyPlane(tmp.appendingPathComponent("rgba"),size,a)
    let count = try buffer(4), mode = try buffer(4), adjust = try buffer(16)
    count.contents().storeBytes(of:UInt32(n),as:UInt32.self)
    settings.withUnsafeBytes { adjust.contents().copyMemory(from:$0.baseAddress!,byteCount:16) }
    var time = 0.0
    if settings != [1,1,1,0] {
        mode.contents().storeBytes(of:UInt32(0),as:UInt32.self)
        time += try dispatch("tfFilter",n,[a,b,count,mode,adjust])
        swap(&a,&b)
    }
    if op == 8 {
        let distances = try buffer(size)
        for axis in 0..<4 {
            mode.contents().storeBytes(of:UInt32(axis),as:UInt32.self)
            time += try dispatch("tfChamfer",axis < 2 ? n*2-1 : n,[a,distances,b,count,mode],rows:1)
        }
        swap(&a,&b)
    } else if op > 0 {
        mode.contents().storeBytes(of:UInt32(op),as:UInt32.self)
        time += try dispatch("tfFilter",n,[a,b,count,mode,adjust])
        swap(&a,&b)
    }
    try Data(bytesNoCopy:a.contents(),count:size,deallocator:.none).write(to:tmp.appendingPathComponent("result"),options:.withoutOverwriting)
    withExtendedLifetime(a) {}
    try metrics(tmp,["filter_ms":time])
}

do {
    library = try device.makeLibrary(source:shaderSource,options:options)
    if args.count == 2 && args[1] == "check" {
        for name in ["tfRaster","tfMaps","tfFilter","tfChamfer"] { _ = try pipeline(name) }
        print("Metal ready on " + device.name)
    } else if args.count >= 3 {
        let out = URL(fileURLWithPath:args[2],isDirectory:true)
        switch args[1] {
        case "render": try render(out)
        case "filter": try filter(out)
        default: throw Failure.arguments
        }
    } else { throw Failure.arguments }
} catch {
    let message = "TextureForge Metal: \(error)\n"
    FileHandle.standardError.write(Data(message.utf8))
    if args.count >= 3 {
        try? Data(message.utf8).write(to:URL(fileURLWithPath:args[2]).appendingPathComponent(".writing/error"),options:.withoutOverwriting)
    }
    exit(1)
}
