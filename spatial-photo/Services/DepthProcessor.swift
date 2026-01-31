//
//  DepthProcessor.swift
//  spatial-photo
//

import CoreML
import Vision
import CoreGraphics
import os.log

private let logger = Logger(subsystem: "spatial-photo", category: "DepthProcessor")

/// Actor for thread-safe depth estimation using CoreML
actor DepthProcessor {
    /// Model input size expected by Depth Anything V2
    static let modelInputSize = CGSize(width: 518, height: 392)

    private var model: VNCoreMLModel?

    /// Initialize the depth processor by loading the CoreML model
    init() async throws {
        logger.info("🚀 Initializing DepthProcessor...")

        let config = MLModelConfiguration()

        // Use CPU only on simulator (MPSGraph not supported)
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        logger.info("📱 Running on Simulator - using CPU only")
        #else
        config.computeUnits = .all
        logger.info("📱 Running on Device - using all compute units (Neural Engine)")
        #endif

        // Load the compiled model from bundle
        guard let modelURL = Bundle.main.url(
            forResource: "DepthAnythingV2SmallF16",
            withExtension: "mlmodelc"
        ) else {
            logger.error("❌ Model file not found in bundle")
            throw DepthProcessorError.modelNotFound
        }

        logger.info("📦 Found model at: \(modelURL.path)")

        do {
            logger.info("⏳ Loading MLModel...")
            let mlModel = try MLModel(contentsOf: modelURL, configuration: config)
            logger.info("✅ MLModel loaded successfully")

            logger.info("⏳ Creating VNCoreMLModel...")
            self.model = try VNCoreMLModel(for: mlModel)
            logger.info("✅ VNCoreMLModel created successfully")

            // Log model description
            let description = mlModel.modelDescription
            logger.info("📊 Model inputs: \(description.inputDescriptionsByName.keys.joined(separator: ", "))")
            logger.info("📊 Model outputs: \(description.outputDescriptionsByName.keys.joined(separator: ", "))")

        } catch {
            logger.error("❌ Failed to load model: \(error.localizedDescription)")
            throw error
        }

        logger.info("✅ DepthProcessor initialized successfully")
    }

    /// Process an image to generate a depth map
    /// - Parameter image: Input CGImage
    /// - Returns: Tuple of depth map image and normalized depth values
    func processDepth(for image: CGImage) async throws -> (depthImage: CGImage, depthValues: [[Float]]) {
        logger.info("🖼️ Processing depth for image: \(image.width)x\(image.height)")

        guard let model = model else {
            logger.error("❌ Model not loaded")
            throw DepthProcessorError.modelNotLoaded
        }

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNCoreMLRequest(model: model) { [self] request, error in
                if let error = error {
                    logger.error("❌ VNCoreMLRequest error: \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                    return
                }

                logger.info("📥 Processing VNCoreMLRequest results...")
                logger.info("📊 Results type: \(String(describing: type(of: request.results)))")
                logger.info("📊 Results count: \(request.results?.count ?? 0)")

                guard let results = request.results, !results.isEmpty else {
                    logger.error("❌ No results returned")
                    continuation.resume(throwing: DepthProcessorError.invalidOutput)
                    return
                }

                // Log all result types for debugging
                for (index, result) in results.enumerated() {
                    logger.info("📊 Result[\(index)] type: \(String(describing: type(of: result)))")
                }

                // Try VNPixelBufferObservation first (common for depth/image-to-image models)
                if let pixelBufferResults = results as? [VNPixelBufferObservation],
                   let firstResult = pixelBufferResults.first {
                    logger.info("📊 Got VNPixelBufferObservation")
                    let pixelBuffer = firstResult.pixelBuffer
                    let width = CVPixelBufferGetWidth(pixelBuffer)
                    let height = CVPixelBufferGetHeight(pixelBuffer)
                    let pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)
                    logger.info("📊 PixelBuffer: \(width)x\(height), format: \(pixelFormat)")

                    guard let depthData = self.convertPixelBufferToDepthData(pixelBuffer) else {
                        logger.error("❌ Failed to convert PixelBuffer to depth data")
                        continuation.resume(throwing: DepthProcessorError.invalidOutput)
                        return
                    }

                    logger.info("✅ Depth data created: \(depthData.depthImage.width)x\(depthData.depthImage.height)")
                    logger.info("✅ Depth values: \(depthData.depthValues.count) rows x \(depthData.depthValues.first?.count ?? 0) cols")
                    continuation.resume(returning: depthData)
                    return
                }

                // Try VNCoreMLFeatureValueObservation (for models that output MLMultiArray)
                if let featureResults = results as? [VNCoreMLFeatureValueObservation],
                   let firstResult = featureResults.first {
                    logger.info("📊 Got VNCoreMLFeatureValueObservation")
                    logger.info("📊 Feature name: \(firstResult.featureName)")

                    guard let multiArray = firstResult.featureValue.multiArrayValue else {
                        logger.error("❌ Feature value is not MLMultiArray")
                        logger.error("   Feature type: \(firstResult.featureValue.type.rawValue)")
                        continuation.resume(throwing: DepthProcessorError.invalidOutput)
                        return
                    }

                    let shape = multiArray.shape.map { $0.intValue }
                    logger.info("📊 MLMultiArray shape: \(shape)")
                    logger.info("📊 MLMultiArray dataType: \(multiArray.dataType.rawValue)")

                    guard let depthData = multiArray.toDepthData() else {
                        logger.error("❌ Failed to convert MLMultiArray to depth data")
                        continuation.resume(throwing: DepthProcessorError.invalidOutput)
                        return
                    }

                    logger.info("✅ Depth data created: \(depthData.depthImage.width)x\(depthData.depthImage.height)")
                    logger.info("✅ Depth values: \(depthData.depthValues.count) rows x \(depthData.depthValues.first?.count ?? 0) cols")
                    continuation.resume(returning: depthData)
                    return
                }

                // Unknown result type
                logger.error("❌ Unsupported result type: \(String(describing: type(of: results.first)))")
                continuation.resume(throwing: DepthProcessorError.invalidOutput)
            }

            // Scale image to fill model input while preserving aspect ratio
            request.imageCropAndScaleOption = .scaleFill

            logger.info("⏳ Performing VNImageRequestHandler...")

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
                logger.info("✅ VNImageRequestHandler completed")
            } catch {
                logger.error("❌ VNImageRequestHandler failed: \(error.localizedDescription)")
                continuation.resume(throwing: error)
            }
        }
    }

    /// Convert CVPixelBuffer to depth data (CGImage + normalized float array)
    private func convertPixelBufferToDepthData(_ pixelBuffer: CVPixelBuffer) -> (depthImage: CGImage, depthValues: [[Float]])? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)

        logger.info("📊 Converting PixelBuffer: \(width)x\(height), bytesPerRow: \(bytesPerRow)")
        logger.info("📊 Pixel format: \(pixelFormat) (0x\(String(format: "%08X", pixelFormat)))")

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            logger.error("❌ Failed to get base address")
            return nil
        }

        var values: [[Float]] = Array(repeating: Array(repeating: 0, count: width), count: height)
        var minVal: Float = .greatestFiniteMagnitude
        var maxVal: Float = -.greatestFiniteMagnitude

        // Handle different pixel formats
        switch pixelFormat {
        case kCVPixelFormatType_OneComponent32Float:
            // Single channel 32-bit float (most common for depth)
            logger.info("📊 Format: OneComponent32Float")
            let floatBuffer = baseAddress.assumingMemoryBound(to: Float.self)
            let floatsPerRow = bytesPerRow / MemoryLayout<Float>.size

            for y in 0..<height {
                for x in 0..<width {
                    let val = floatBuffer[y * floatsPerRow + x]
                    values[y][x] = val
                    if val.isFinite {
                        minVal = min(minVal, val)
                        maxVal = max(maxVal, val)
                    }
                }
            }

        case kCVPixelFormatType_OneComponent16Half:
            // Single channel 16-bit float (Float16)
            logger.info("📊 Format: OneComponent16Half")
            let halfBuffer = baseAddress.assumingMemoryBound(to: UInt16.self)
            let halfsPerRow = bytesPerRow / MemoryLayout<UInt16>.size

            for y in 0..<height {
                for x in 0..<width {
                    let halfBits = halfBuffer[y * halfsPerRow + x]
                    let val = float16ToFloat32(halfBits)
                    values[y][x] = val
                    if val.isFinite {
                        minVal = min(minVal, val)
                        maxVal = max(maxVal, val)
                    }
                }
            }

        case kCVPixelFormatType_DepthFloat32:
            // Depth float32 format
            logger.info("📊 Format: DepthFloat32")
            let floatBuffer = baseAddress.assumingMemoryBound(to: Float.self)
            let floatsPerRow = bytesPerRow / MemoryLayout<Float>.size

            for y in 0..<height {
                for x in 0..<width {
                    let val = floatBuffer[y * floatsPerRow + x]
                    values[y][x] = val
                    if val.isFinite {
                        minVal = min(minVal, val)
                        maxVal = max(maxVal, val)
                    }
                }
            }

        case kCVPixelFormatType_OneComponent8:
            // Single channel 8-bit (grayscale)
            logger.info("📊 Format: OneComponent8")
            let byteBuffer = baseAddress.assumingMemoryBound(to: UInt8.self)

            for y in 0..<height {
                for x in 0..<width {
                    let val = Float(byteBuffer[y * bytesPerRow + x]) / 255.0
                    values[y][x] = val
                    minVal = min(minVal, val)
                    maxVal = max(maxVal, val)
                }
            }

        default:
            logger.error("❌ Unsupported pixel format: \(pixelFormat)")
            return nil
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

        // Create grayscale CGImage
        logger.info("⏳ Creating grayscale image...")
        guard let cgImage = createGrayscaleImage(from: values, width: width, height: height) else {
            logger.error("❌ Failed to create grayscale image")
            return nil
        }

        return (cgImage, values)
    }

    /// Convert Float16 bits to Float32
    private func float16ToFloat32(_ halfBits: UInt16) -> Float {
        let sign = UInt32((halfBits >> 15) & 0x1)
        let exponent = UInt32((halfBits >> 10) & 0x1F)
        let mantissa = UInt32(halfBits & 0x3FF)

        var result: UInt32

        if exponent == 0 {
            if mantissa == 0 {
                // Zero (positive or negative)
                result = sign << 31
            } else {
                // Denormalized number - convert to normalized float32
                // Find the position of the leading 1 bit in mantissa
                var m = mantissa
                var shift: Int32 = 0
                while (m & 0x400) == 0 {
                    m <<= 1
                    shift += 1
                }
                m &= 0x3FF // Remove the implicit leading 1
                // Calculate the float32 exponent: -14 (half denorm bias) - shift + 127 (float bias)
                let exp32 = UInt32(max(0, 127 - 14 - Int(shift)))
                result = (sign << 31) | (exp32 << 23) | (m << 13)
            }
        } else if exponent == 31 {
            // Inf or NaN
            result = (sign << 31) | 0x7F800000 | (mantissa << 13)
        } else {
            // Normalized number
            // Exponent conversion: exp16 - 15 + 127 = exp16 + 112
            result = (sign << 31) | ((exponent + 112) << 23) | (mantissa << 13)
        }

        return Float(bitPattern: result)
    }

    /// Create a grayscale CGImage from normalized float values
    private func createGrayscaleImage(from values: [[Float]], width: Int, height: Int) -> CGImage? {
        var pixelData = [UInt8](repeating: 0, count: width * height)

        for y in 0..<height {
            for x in 0..<width {
                pixelData[y * width + x] = UInt8(min(max(values[y][x] * 255, 0), 255))
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceGray()

        guard let provider = CGDataProvider(data: Data(pixelData) as CFData) else {
            return nil
        }

        return CGImage(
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
        )
    }
}

/// Errors that can occur during depth processing
enum DepthProcessorError: LocalizedError {
    case modelNotFound
    case modelNotLoaded
    case invalidOutput
    case processingFailed

    var errorDescription: String? {
        switch self {
        case .modelNotFound:
            return "Depth model not found in app bundle"
        case .modelNotLoaded:
            return "Depth model failed to initialize"
        case .invalidOutput:
            return "Model produced invalid output"
        case .processingFailed:
            return "Depth processing failed"
        }
    }
}
