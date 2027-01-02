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
