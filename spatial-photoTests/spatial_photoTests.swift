//
//  spatial_photoTests.swift
//  spatial-photoTests
//
//  Created by Errol Brandt on 31/1/2026.
//

import XCTest
import CoreGraphics
import CoreML
import UniformTypeIdentifiers
@testable import spatial_photo

// MARK: - SpatialPhotoData Tests

@MainActor
final class SpatialPhotoDataTests: XCTestCase {

    func testProcessingStateIsProcessing() {
        XCTAssertFalse(ProcessingState.idle.isProcessing)
        XCTAssertTrue(ProcessingState.loadingImage.isProcessing)
        XCTAssertTrue(ProcessingState.processingDepth.isProcessing)
        XCTAssertTrue(ProcessingState.generatingMesh.isProcessing)
        XCTAssertFalse(ProcessingState.ready.isProcessing)
        XCTAssertFalse(ProcessingState.error("test").isProcessing)
    }

    func testProcessingStateEquality() {
        XCTAssertEqual(ProcessingState.idle, ProcessingState.idle)
        XCTAssertEqual(ProcessingState.error("test"), ProcessingState.error("test"))
        XCTAssertNotEqual(ProcessingState.idle, ProcessingState.ready)
        XCTAssertNotEqual(ProcessingState.error("a"), ProcessingState.error("b"))
    }
}

// MARK: - MLMultiArray Extension Tests

final class MLMultiArrayExtensionTests: XCTestCase {

    func testToDepthDataWith2DArray() throws {
        // Create a 4x4 test array
        let shape: [NSNumber] = [4, 4]
        let multiArray = try MLMultiArray(shape: shape, dataType: .float32)

        // Fill with gradient values (0 to 15)
        for i in 0..<16 {
            multiArray[i] = NSNumber(value: Float(i))
        }

        let result = multiArray.toDepthData()

        XCTAssertNotNil(result, "toDepthData should return non-nil for valid input")

        if let (depthImage, depthValues) = result {
            // Check dimensions
            XCTAssertEqual(depthValues.count, 4, "Height should be 4")
            XCTAssertEqual(depthValues[0].count, 4, "Width should be 4")

            // Check normalization (values should be 0-1)
            let minValue = depthValues.flatMap { $0 }.min() ?? -1
            let maxValue = depthValues.flatMap { $0 }.max() ?? 2

            XCTAssertGreaterThanOrEqual(minValue, 0.0, "Min value should be >= 0")
            XCTAssertLessThanOrEqual(maxValue, 1.0, "Max value should be <= 1")

            // Check image dimensions
            XCTAssertEqual(depthImage.width, 4)
            XCTAssertEqual(depthImage.height, 4)
        }
    }

    func testToDepthDataWith3DArray() throws {
        // Create a 1x3x3 test array (batch x height x width)
        let shape: [NSNumber] = [1, 3, 3]
        let multiArray = try MLMultiArray(shape: shape, dataType: .float32)

        // Fill with values
        for i in 0..<9 {
            multiArray[i] = NSNumber(value: Float(i) * 10)
        }

        let result = multiArray.toDepthData()

        XCTAssertNotNil(result, "toDepthData should handle 3D arrays")

        if let (depthImage, depthValues) = result {
            XCTAssertEqual(depthValues.count, 3, "Height should be 3")
            XCTAssertEqual(depthValues[0].count, 3, "Width should be 3")
            XCTAssertEqual(depthImage.width, 3)
            XCTAssertEqual(depthImage.height, 3)
        }
    }

    func testToDepthDataWithUniformValues() throws {
        // Test edge case: all values are the same
        let shape: [NSNumber] = [2, 2]
        let multiArray = try MLMultiArray(shape: shape, dataType: .float32)

        for i in 0..<4 {
            multiArray[i] = NSNumber(value: 5.0)
        }

        let result = multiArray.toDepthData()
        XCTAssertNotNil(result, "Should handle uniform values")

        if let (_, depthValues) = result {
            // When all values are the same, normalization should result in zeros
            for row in depthValues {
                for value in row {
                    XCTAssertEqual(value, 0.0, accuracy: 0.001)
                }
            }
        }
    }

    func testToDepthDataWithInvalidShape() throws {
        // Test 1D array (should fail)
        let shape: [NSNumber] = [10]
        let multiArray = try MLMultiArray(shape: shape, dataType: .float32)

        let result = multiArray.toDepthData()
        XCTAssertNil(result, "Should return nil for 1D arrays")
    }
}

// MARK: - SpatialPhotoMeshGenerator Tests
// Note: Tests that generate actual MeshResource are removed as they require
// RealityKit/Metal which is not fully supported in the visionOS Simulator.

@MainActor
final class SpatialPhotoMeshGeneratorTests: XCTestCase {

    func testMeshGeneratorInitialization() {
        let generator = SpatialPhotoMeshGenerator()

        XCTAssertEqual(generator.gridWidth, 256)
        XCTAssertEqual(generator.gridHeight, 192)
        XCTAssertEqual(generator.displacementScale, 0.15, accuracy: 0.001)
    }

    func testMeshGeneratorCustomInitialization() {
        let generator = SpatialPhotoMeshGenerator(
            gridWidth: 64,
            gridHeight: 48,
            displacementScale: 0.25
        )

        XCTAssertEqual(generator.gridWidth, 64)
        XCTAssertEqual(generator.gridHeight, 48)
        XCTAssertEqual(generator.displacementScale, 0.25, accuracy: 0.001)
    }
}

// MARK: - CGImage Extension Tests

final class CGImageExtensionTests: XCTestCase {

    func testCreateTestImage() -> CGImage? {
        // Create a simple test image
        let width = 100
        let height = 100
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Fill with a gradient
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        return context.makeImage()
    }

    func testToPixelBufferDefaultSize() {
        guard let testImage = testCreateTestImage() else {
            XCTFail("Could not create test image")
            return
        }

        let pixelBuffer = testImage.toPixelBuffer()

        XCTAssertNotNil(pixelBuffer, "Should create pixel buffer")

        if let buffer = pixelBuffer {
            XCTAssertEqual(CVPixelBufferGetWidth(buffer), 518)
            XCTAssertEqual(CVPixelBufferGetHeight(buffer), 392)
        }
    }

    func testToPixelBufferCustomSize() {
        guard let testImage = testCreateTestImage() else {
            XCTFail("Could not create test image")
            return
        }

        let customSize = CGSize(width: 256, height: 256)
        let pixelBuffer = testImage.toPixelBuffer(targetSize: customSize)

        XCTAssertNotNil(pixelBuffer, "Should create pixel buffer with custom size")

        if let buffer = pixelBuffer {
            XCTAssertEqual(CVPixelBufferGetWidth(buffer), 256)
            XCTAssertEqual(CVPixelBufferGetHeight(buffer), 256)
        }
    }
}

// MARK: - ImageLoader Tests

final class ImageLoaderTests: XCTestCase {

    func testSupportedTypesContainsCommonFormats() {
        let types = ImageLoader.supportedTypes

        XCTAssertTrue(types.contains(.jpeg), "Should support JPEG")
        XCTAssertTrue(types.contains(.png), "Should support PNG")
        XCTAssertTrue(types.contains(.heic), "Should support HEIC")
    }

    func testImageLoaderWithInvalidURL() async {
        let loader = ImageLoader()
        let invalidURL = URL(fileURLWithPath: "/nonexistent/path/to/image.jpg")

        do {
            _ = try await loader.loadImage(from: invalidURL)
            XCTFail("Should throw error for invalid URL")
        } catch {
            // Expected behavior
            XCTAssertTrue(error is ImageLoadError || error is CocoaError)
        }
    }

    func testImageLoaderWithTestImage() async throws {
        let loader = ImageLoader()

        // Use the bundled test image
        guard let testImageURL = Bundle.main.url(forResource: "hiking-daintree", withExtension: "jpg") else {
            throw XCTSkip("Test image not found in bundle - run from Xcode")
        }

        let image = try await loader.loadImage(from: testImageURL)

        XCTAssertGreaterThan(image.width, 0)
        XCTAssertGreaterThan(image.height, 0)
    }
}

// MARK: - DepthProcessor Tests

final class DepthProcessorTests: XCTestCase {

    func testModelInputSize() {
        XCTAssertEqual(DepthProcessor.modelInputSize.width, 518)
        XCTAssertEqual(DepthProcessor.modelInputSize.height, 392)
    }

    func testDepthProcessorInitialization() async throws {
        // This test verifies the model can be loaded
        // Will fail if model is not in bundle
        do {
            let processor = try await DepthProcessor()
            XCTAssertNotNil(processor)
        } catch DepthProcessorError.modelNotFound {
            throw XCTSkip("CoreML model not found in bundle - run from Xcode to include model")
        }
    }

    func testDepthProcessorWithTestImage() async throws {
        // Skip if running outside Xcode (model won't be bundled)
        guard Bundle.main.url(forResource: "DepthAnythingV2SmallF16", withExtension: "mlmodelc") != nil else {
            throw XCTSkip("CoreML model not found - run from Xcode")
        }

        let processor = try await DepthProcessor()

        // Create a simple test image
        let width = 256
        let height = 256
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let testImage = context.makeImage() else {
            XCTFail("Could not create test image")
            return
        }

        let (depthImage, depthValues) = try await processor.processDepth(for: testImage)

        XCTAssertGreaterThan(depthImage.width, 0)
        XCTAssertGreaterThan(depthImage.height, 0)
        XCTAssertFalse(depthValues.isEmpty)
        XCTAssertFalse(depthValues[0].isEmpty)
    }
}

// MARK: - ViewModel Tests

@MainActor
final class SpatialPhotoViewModelTests: XCTestCase {

    func testViewModelInitialState() {
        let viewModel = SpatialPhotoViewModel()

        XCTAssertEqual(viewModel.processingState, .idle)
        XCTAssertNil(viewModel.spatialPhotoData)
        XCTAssertNil(viewModel.meshResource)
        XCTAssertNil(viewModel.photoTexture)
        XCTAssertFalse(viewModel.showImmersiveSpace)
        XCTAssertFalse(viewModel.immersiveSpaceIsShown)
    }

    func testViewModelReset() {
        let viewModel = SpatialPhotoViewModel()

        // Modify state
        viewModel.showImmersiveSpace = true
        viewModel.immersiveSpaceIsShown = true

        // Reset
        viewModel.reset()

        XCTAssertEqual(viewModel.processingState, .idle)
        XCTAssertNil(viewModel.spatialPhotoData)
        XCTAssertNil(viewModel.meshResource)
        XCTAssertNil(viewModel.photoTexture)
        XCTAssertFalse(viewModel.showImmersiveSpace)
    }

    func testViewModelProcessImageWithInvalidURL() async {
        let viewModel = SpatialPhotoViewModel()

        // Wait for depth processor to initialize
        try? await Task.sleep(nanoseconds: 500_000_000)

        let invalidURL = URL(fileURLWithPath: "/nonexistent/image.jpg")
        await viewModel.processImage(from: invalidURL)

        // Should be in error state
        if case .error = viewModel.processingState {
            // Expected
        } else {
            XCTFail("Should be in error state after processing invalid URL")
        }
    }
}
