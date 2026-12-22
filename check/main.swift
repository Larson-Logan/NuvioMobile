// Replays what mpv and MoltenVK do to the layer, on a bare pthread named "vo".
import Foundation
import UIKit
import Metal

final class PlayerPictureInPictureController {
    func submit(_ buffer: CVPixelBuffer, pts: Double, isPictureInPictureFrame: Bool) {}
}
var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failed += 1 }; fflush(stdout) }
func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func vo(_ work: @escaping () -> Void) {
    let box = Unmanaged.passRetained(work as AnyObject)
    var t: pthread_t?
    pthread_create(&t, nil, { p in
        pthread_setname_np("vo")
        (Unmanaged<AnyObject>.fromOpaque(p).takeRetainedValue() as! () -> Void)()
        return nil
    }, box.toOpaque())
    pthread_join(t!, nil)  // the main thread waits, as in vo_destroy
}
let size = CGSize(width: 1920, height: 1080)
let layer = MetalLayer()
layer.contentsGravity = .resize
layer.device = MTLCreateSystemDefaultDevice()
layer.pixelFormat = .rgba16Float
layer.framebufferOnly = false
layer.wantsExtendedDynamicRangeContent = true
layer.drawableSize = size
pump(0.2)
let pq = CGColorSpace(name: CGColorSpace.itur_2100_PQ)!, srgb = CGColorSpace(name: CGColorSpace.sRGB)!
check(layer.device != nil, "has a Metal device")
print("RUN video output start"); fflush(stdout)
var read: CGColorSpace?
for _ in 0..<3 {
    vo {
        layer.framebufferOnly = true
        layer.drawableSize = size
        layer.device = layer.device
        layer.pixelFormat = .rgba16Float
        layer.maximumDrawableCount = 3
        layer.minificationFilter = .linear
        layer.magnificationFilter = .linear
        layer.contentsGravity = .resizeAspect
        layer.framebufferOnly = false
        layer.isOpaque = true
        layer.wantsExtendedDynamicRangeContent = true
        layer.edrMetadata = CAEDRMetadata.hdr10(minLuminance: 0.01, maxLuminance: 1000, opticalOutputScale: 100)
        layer.colorspace = srgb
        layer.colorspace = pq
        read = layer.colorspace
        layer.setNeedsDisplay()
        layer.setNeedsDisplay(CGRect(x: 0, y: 0, width: 10, height: 10))
    }
}
check(true, "video thread ended")
check(read == pq, "color space read right after the write is the new one")
pump(0.3)
check(layer.colorspace == pq, "color space applied")
check(layer.contentsGravity == .resizeAspect, "gravity applied (\(layer.contentsGravity.rawValue))")
check(layer.isOpaque, "opacity applied")
let probe = CAMetalLayer()
probe.edrMetadata = CAEDRMetadata.hdr10(minLuminance: 0.01, maxLuminance: 1000, opticalOutputScale: 100)
if probe.edrMetadata != nil { check(layer.edrMetadata != nil, "EDR metadata applied") }
else { print("SKIP EDR metadata applied (this simulator doesn't keep EDR metadata, even set on the main thread)"); fflush(stdout) }
check(layer.framebufferOnly == false, "framebufferOnly stays off")
vo { layer.drawableSize = CGSize(width: 1280, height: 720) }
pump(0.3); check(layer.drawableSize == CGSize(width: 1280, height: 720), "size from the video thread applied")
vo { layer.drawableSize = CGSize(width: 640, height: 360) }
layer.drawableSize = CGSize(width: 1080, height: 1920)
pump(0.3); check(layer.drawableSize == CGSize(width: 1080, height: 1920), "a rotation is not undone")
vo { layer.drawableSize = CGSize(width: 800, height: 450); layer.drawableSize = CGSize(width: 960, height: 540) }
pump(0.3); check(layer.drawableSize == CGSize(width: 960, height: 540), "two sizes in a row end at the second")
vo { layer.drawableSize = CGSize(width: 640, height: 360); layer.drawableSize = CGSize(width: 960, height: 540) }
pump(0.3); check(layer.drawableSize == CGSize(width: 960, height: 540), "a new size and back ends at the original")
vo { layer.drawableSize = CGSize(width: 640, height: 360) }
layer.drawableSize = CGSize(width: 1080, height: 1920); layer.drawableSize = CGSize(width: 960, height: 540)
pump(0.3); check(layer.drawableSize == CGSize(width: 960, height: 540), "a rotation there and back is not undone")
vo { layer.colorspace = pq }; vo { layer.colorspace = nil }
check(layer.colorspace == nil, "clearing the color space is seen at once")
pump(0.3); check(layer.colorspace == nil, "color space cleared")
vo { check(layer.nextDrawable() != nil, "video thread gets a drawable") }
print(failed == 0 ? "ALL PASSED" : "FAILED \(failed)")
exit(failed == 0 ? 0 : 1)
