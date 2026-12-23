// Pack local type samples, SF symbol masks and plates for the ARM renderer.
import AppKit
import CoreText
import CoreGraphics
import Foundation
let src = URL(fileURLWithPath:CommandLine.arguments[1])
let dest = URL(fileURLWithPath:CommandLine.arguments[2])
var data=Data()
func put(_ value:Int){var n=Int32(value).littleEndian; withUnsafeBytes(of:&n){data.append(contentsOf:$0)}}
func canvas(_ w:Int,_ h:Int, _ draw:(CGContext)->Void)->[UInt8] {
 var pixels=[UInt8](repeating:0,count:w*h)
 pixels.withUnsafeMutableBytes{ bytes in
  let g=CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
  g.setShouldAntialias(true);g.setShouldSmoothFonts(false);g.interpolationQuality = .high
  g.setFillColor(gray:1,alpha:1);draw(g)
 }
 return pixels
}
let fonts:[(String,Int)] = [
 ("IowanOldStyle-Bold",70),("IowanOldStyle-Roman",82),("IowanOldStyle-Bold",52),
 ("IowanOldStyle-Bold",38),("IowanOldStyle-Roman",42),("IowanOldStyle-Italic",37),
 ("medium",31),("bold",33),("regular",34),("semibold",39),
 ("Menlo-Regular",27),("Menlo-Bold",26),("IowanOldStyle-Bold",64),
 ("IowanOldStyle-Roman",38),("IowanOldStyle-Roman",44),("IowanOldStyle-Roman",50),("IowanOldStyle-Roman",56),("IowanOldStyle-Roman",62),
 ("regular",36),("regular",42),("regular",48),("regular",54),("regular",60)]
let weights:[String:NSFont.Weight]=["medium":.medium,"regular":.regular,"bold":.bold,"semibold":.semibold]
let chars=Array((32...126).map{UniChar($0)}) + [0x201c,0x201d,0x2019,0x2014,0x00b7,0x2026]
put(fonts.count);put(chars.count)
for (name,pts) in fonts {
 let size=CGFloat(pts)
 let f:NSFont = weights[name].map{ NSFont.systemFont(ofSize:size,weight:$0) } ?? NSFont(name:name,size:size)!
 let font=f as CTFont
 for ch in chars {
  var char=ch;var glyph:CGGlyph=0
  CTFontGetGlyphsForCharacters(font,&char,&glyph,1)
  let advance = CTFontGetAdvancesForGlyphs(font,.horizontal,&glyph,nil,1)
  let b=CTFontGetBoundingRectsForGlyphs(font,.horizontal,&glyph,nil,1).integral.insetBy(dx:-2,dy:-2)
  let w=Int(b.width),h=Int(b.height)
  put(Int(advance.rounded()));put(Int(b.minX));put(-Int(b.maxY));put(w);put(h)
  let pixels=canvas(w,h){g in
   var point=CGPoint(x:-b.minX,y:-b.minY)
   CTFontDrawGlyphs(font,&glyph,&point,1,g)
  }
  data.append(contentsOf:pixels)
 }
}
let symbols=["house","books.vertical","bookmark","slider.horizontal.3","chevron.left","chevron.right","arrow.right","moon","bookmark.fill","magnifyingglass","list.bullet","square.grid.2x2","xmark","plus","minus","book.closed","checkmark","arrow.up.arrow.down","sun.max","power","questionmark.circle","textformat.size","arrow.left","book","circle.lefthalf.filled","text.alignleft","xmark.circle.fill","house.fill","books.vertical.fill","ellipsis","chevron.down","chevron.up","rectangle.on.rectangle","sparkle"]
put(symbols.count)
for name in symbols {
 guard let original=NSImage(systemSymbolName:name,accessibilityDescription:nil) else {fatalError(name)}
 // AppKit template colors depend on appearance. Store only the drawing's coverage.
 let symbol = original.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize:100,weight:.medium))!
 let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:112,pixelsHigh:112,
   bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
   colorSpaceName:.deviceRGB,bytesPerRow:112*4,bitsPerPixel:32)!
 let scale = 110/max(symbol.size.width,symbol.size.height)
 let w=symbol.size.width*scale,h=symbol.size.height*scale
 NSGraphicsContext.saveGraphicsState()
 NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
 NSGraphicsContext.current!.cgContext.clear(CGRect(x:0,y:0,width:112,height:112))
 symbol.draw(in:NSRect(x:(112-w)/2,y:(112-h)/2,width:w,height:h),
             from:.zero,operation:.sourceOver,fraction:1)
 NSGraphicsContext.restoreGraphicsState()
 let pixels=(0..<(112*112)).map{bitmap.bitmapData![$0*4+3]}
 precondition(pixels.contains(255) && pixels.contains(0),"Empty symbol mask: \(name)")
 data.append(contentsOf:pixels)
}
let sheet=NSImage(contentsOf:src)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
for i in 0..<6 {
 let p=sheet.cropping(to:CGRect(x:(i%2)*887+3,y:[3,299,595][i/2],width:881,height:289))!
 let px=canvas(881,289){g in g.draw(p,in:CGRect(x:0,y:0,width:881,height:289))}
 data.append(contentsOf:px)
}
try data.write(to:dest,options:.atomic)
