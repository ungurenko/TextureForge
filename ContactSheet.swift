import AppKit
import Foundation

let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let list = try JSONSerialization.jsonObject(with: Data(contentsOf:root.appendingPathComponent("index.json"))) as! [[String:Any]]
let type = CommandLine.arguments[2]
let materials = list.filter { item in
    let cat = item["category"] as! String
    return type == "materials" ? !["noise","pattern"].contains(cat) : type == cat
}
let cols = type == "materials" ? 7 : 5
let width = cols*192+32
let height = 88+((materials.count+cols-1)/cols)*212
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
NSColor(srgbRed:0.065,green:0.094,blue:0.12,alpha:1).setFill()
NSRect(x:0,y:0,width:width,height:height).fill()
func label(_ str:String,_ x:Int,_ top:Int,_ size:CGFloat,_ color:NSColor){
 let attributes:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:size,weight:.medium),.foregroundColor:color]
 (str as NSString).draw(at:NSPoint(x:x,y:height-top),withAttributes:attributes)
}
label("TextureForge",24,49,26,.white)
let russian = CommandLine.arguments.dropFirst(3).first == "ru"
let titles = russian
    ? ["materials":"\(materials.count) материала","noise":"Галерея шумов","pattern":"Галерея узоров"]
    : ["materials":"\(materials.count) materials","noise":"Noise gallery","pattern":"Pattern gallery"]
label(titles[type]!,211,45,17,.systemTeal)
for (i,item) in materials.enumerated(){
 let x=24+(i%cols)*192, y=72+(i/cols)*212
 let name=item["name"] as! String
 let id=item["id"] as! String
 let map=type=="materials" ? "preview" : "basecolor"
 let image=NSImage(contentsOf:root.appendingPathComponent("\(id)/\(map).png"))!
 let bounds=NSRect(x:x,y:height-y-176,width:176,height:176)
 NSGraphicsContext.saveGraphicsState()
 NSBezierPath(roundedRect:bounds,xRadius:8,yRadius:8).addClip()
 image.draw(in:bounds)
 NSGraphicsContext.restoreGraphicsState()
 label(name,x,y+198,name.count>22 ? 11 : 13,.white)
}
try bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(type+".png"))
