import Foundation
import CoreGraphics
import ImageIO

/// 画像のデータを、丸ごと展開せずに調べたり縮めたりする
public enum ImageData
{
    /// 向きを反映した、画像の大きさ(ピクセル)
    public static func pixelSize(of data: Data) -> CGSize?
    {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return self.pixelSize(of: source)
    }
    
    private static func pixelSize(of source: CGImageSource) -> CGSize?
    {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
    
    /// 実際の画像の形式(public.heic など)。画像でなければ nil
    public static func typeIdentifier(of data: Data) -> String?
    {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        return CGImageSourceGetType(source) as String?
    }
    
    /// 途中で形式が変わった(圧縮し直された)だけの、同じ画像らしいか。大きさが同じで、縮めた絵がほぼ同じなら true
    static func looksSame(_ data: Data, _ otherData: Data) -> Bool
    {
        guard let size = self.pixelSize(of: data), let otherSize = self.pixelSize(of: otherData), size == otherSize,
              let pixels = self.smallPixels(of: data), let otherPixels = self.smallPixels(of: otherData)
        else { return false }
        
        let difference = zip(pixels, otherPixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(difference) / Double(pixels.count) < 3
    }
    
    /// 64×64 の白黒に縮めたときの明るさ
    private static func smallPixels(of data: Data) -> [UInt8]?
    {
        let side = 64
        guard let image = self.thumbnail(from: data, filling: CGSize(width: side, height: side)) else { return nil }
        
        var pixels = [UInt8](repeating: 0, count: side * side)
        let isDrawn = pixels.withUnsafeMutableBytes { (buffer) -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? pixels : nil
    }
    
    /// size の枠を埋められる大きさまで縮めた画像。縦横比は元のまま
    public static func thumbnail(from data: Data, filling size: CGSize) -> CGImage?
    {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let pixelSize = self.pixelSize(of: source)
        else { return nil }
        
        let scale = min(1, max(size.width / pixelSize.width, size.height / pixelSize.height))
        // とても細長い画像でも、大きくなりすぎないようにする
        let length = min(2000, max(1, (max(pixelSize.width, pixelSize.height) * scale).rounded(.up)))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Int(length)]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
