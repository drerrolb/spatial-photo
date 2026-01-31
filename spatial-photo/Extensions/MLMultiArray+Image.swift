//
//  MLMultiArray+Image.swift
//  spatial-photo
//

import CoreML
import CoreGraphics
import os.log

private let logger = Logger(subsystem: "spatial-photo", category: "MLMultiArray")

extension MLMultiArray {
    /// Convert depth prediction MLMultiArray to normalized Float array and CGImage
    /// - Returns: Tuple containing grayscale depth image and 2D array of normalized depth values
    func toDepthData() -> (depthImage: CGImage, depthValues: [[Float]])? {
        let shape = self.shape.map { $0.intValue }
        logger.info("📊 Converting MLMultiArray with shape: \(shape)")
        logger.info("📊 Data type: \(self.dataType.rawValue)")

        // Depth models typically output [1, height, width] or [height, width]
        guard shape.count >= 2 else {
            logger.error("❌ Invalid shape: need at least 2 dimensions, got \(shape.count)")
            return nil
        }

        let height: Int
        let width: Int

        if shape.count == 3 {
            height = shape[1]
            width = shape[2]
            logger.info("📊 3D array detected: batch=\(shape[0]), height=\(height), width=\(width)")
        } else if shape.count == 4 {
            // Some models output [1, 1, height, width] or [1, height, width, 1]
            height = shape[2]
            width = shape[3]
            logger.info("📊 4D array detected: \(shape[0])x\(shape[1])x\(height)x\(width)")
        } else {
            height = shape[0]
            width = shape[1]
            logger.info("📊 2D array detected: height=\(height), width=\(width)")
        }

        logger.info("⏳ Extracting \(width * height) values...")

        // Extract values and find min/max for normalization
        var values: [[Float]] = Array(repeating: Array(repeating: 0, count: width), count: height)
        var minVal: Float = .greatestFiniteMagnitude
        var maxVal: Float = -.greatestFiniteMagnitude

        // Use flat indexing for efficiency
        let pointer = self.dataPointer.bindMemory(to: Float.self, capacity: self.count)

        for y in 0..<height {
            for x in 0..<width {
                let flatIndex: Int
                if shape.count == 3 {
                    flatIndex = y * width + x
                } else if shape.count == 4 {
                    flatIndex = y * width + x
                } else {
                    flatIndex = y * width + x
                }

                let val = pointer[flatIndex]
                values[y][x] = val
                minVal = min(minVal, val)
                maxVal = max(maxVal, val)
            }
        }

        logger.info("📊 Value range: min=\(minVal), max=\(maxVal)")

        // Normalize to 0-1 range
        let range = maxVal - minVal
        if range > 0 {
            logger.info("⏳ Normalizing values...")
            for y in 0..<height {
                for x in 0..<width {
                    values[y][x] = (values[y][x] - minVal) / range
                }
            }
        } else {
            logger.warning("⚠️ All values are the same (\(minVal)), setting to 0")
        }

        // Create grayscale CGImage from normalized values
        logger.info("⏳ Creating grayscale image...")
        guard let cgImage = createGrayscaleImage(from: values, width: width, height: height) else {
            logger.error("❌ Failed to create grayscale image")
            return nil
        }

        logger.info("✅ Depth data created: \(cgImage.width)x\(cgImage.height)")
        return (cgImage, values)
    }

    private func createGrayscaleImage(from values: [[Float]], width: Int, height: Int) -> CGImage? {
        var pixelData = [UInt8](repeating: 0, count: width * height)

        for y in 0..<height {
            for x in 0..<width {
                // Map normalized value to 0-255
                pixelData[y * width + x] = UInt8(values[y][x] * 255)
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceGray()

        // Create image from pixel data
        guard let provider = CGDataProvider(data: Data(pixelData) as CFData) else {
            logger.error("❌ Failed to create data provider")
            return nil
        }

        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            logger.error("❌ Failed to create CGImage")
            return nil
        }

        return cgImage
    }
}
