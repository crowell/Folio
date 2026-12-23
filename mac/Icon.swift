import AppKit

let out = URL(fileURLWithPath:CommandLine.arguments[1])
for dim in [16,32,128,256,512] {
 for mult in 1...2 {
  let n=dim*mult
  let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:b)
  let c=NSGraphicsContext.current!.cgContext
  c.scaleBy(x:CGFloat(n)/512,y:CGFloat(n)/512)
  NSColor(white:0.105,alpha:1).setFill()
  NSBezierPath(roundedRect:CGRect(x:42,y:42,width:428,height:428),xRadius:98,yRadius:98).fill()
  for flip in 0...1 {
   c.saveGState()
   if flip==1 { c.translateBy(x:512,y:0);c.scaleBy(x:-1,y:1) }
   c.setFillColor(gray:0.99,alpha:1)
   c.move(to:CGPoint(x:104,y:383))
   c.addCurve(to:CGPoint(x:246,y:332),control1:CGPoint(x:157,y:383),control2:CGPoint(x:204,y:370))
   c.addLine(to:CGPoint(x:246,y:139))
   c.addCurve(to:CGPoint(x:104,y:189),control1:CGPoint(x:198,y:176),control2:CGPoint(x:154,y:189))
   c.closePath();c.fillPath()
   c.move(to:CGPoint(x:104,y:165))
   c.addCurve(to:CGPoint(x:246,y:115),control1:CGPoint(x:157,y:165),control2:CGPoint(x:204,y:153))
   c.setStrokeColor(gray:0.99,alpha:1);c.setLineWidth(14);c.strokePath()
   c.restoreGState()
  }
  NSGraphicsContext.restoreGraphicsState()
  let suffix = mult==1 ? "" : "@2x"
  try b.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("icon_\(dim)x\(dim)\(suffix).png"))
 }
}
