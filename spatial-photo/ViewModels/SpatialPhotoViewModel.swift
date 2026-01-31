//
//  SpatialPhotoViewModel.swift
//  spatial-photo
//

import SwiftUI
import Observation
import RealityKit
import os.log

private let logger = Logger(subsystem: "spatial-photo", category: "ViewModel")

/// Main ViewModel managing the spatial photo processing pipeline
@Observable
@MainActor
class SpatialPhotoViewModel {
    // MARK: - Published State

    /// Current processing state
    var processingState: ProcessingState = .idle

    /// Processed spatial photo data (image + depth)
    var spatialPhotoData: SpatialPhotoData?

    /// Generated mesh for 3D display
    var meshResource: MeshResource?

    /// Photo texture for material
    var photoTexture: TextureResource?

    /// Controls immersive space visibility
    var showImmersiveSpace = false

    /// Tracks if immersive space is currently open
    var immersiveSpaceIsShown = false

    // MARK: - Private Properties

    private let imageLoader = ImageLoader()
    private var depthProcessor: DepthProcessor?
    private let meshGenerator = SpatialPhotoMeshGenerator()

    // MARK: - Initialization

    init() {
        logger.info("🚀 SpatialPhotoViewModel initializing...")
        // Initialize depth processor asynchronously
        Task {
            await initializeDepthProcessor()
        }
    }

    private func initializeDepthProcessor() async {
        logger.info("⏳ Loading depth processor...")
        do {
            depthProcessor = try await DepthProcessor()
            logger.info("✅ Depth processor loaded successfully")
        } catch {
            logger.error("❌ Failed to load depth processor: \(error.localizedDescription)")
            processingState = .error("Failed to load depth model: \(error.localizedDescription)")
        }
    }

    // MARK: - Public Methods

    /// Process an image from the given URL
    /// - Parameter url: File URL of the image to process
    func processImage(from url: URL) async {
        logger.info("📂 Processing image from: \(url.lastPathComponent)")
        processingState = .loadingImage

        do {
            // Step 1: Load image
            logger.info("⏳ Step 1/4: Loading image...")
            let cgImage = try await imageLoader.loadImage(from: url)
            logger.info("✅ Image loaded: \(cgImage.width)x\(cgImage.height), \(cgImage.bitsPerPixel) bpp, colorSpace: \(cgImage.colorSpace?.name ?? "unknown" as CFString)")

            processingState = .processingDepth

            // Step 2: Run depth inference
            logger.info("⏳ Step 2/4: Running depth inference...")
            guard let processor = depthProcessor else {
                logger.error("❌ Depth processor not initialized")
                processingState = .error("Depth processor not initialized. Please try again.")
                return
            }

            let (depthImage, depthValues) = try await processor.processDepth(for: cgImage)
            logger.info("✅ Depth inference complete: \(depthImage.width)x\(depthImage.height)")

            let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
            spatialPhotoData = SpatialPhotoData(
                originalImage: cgImage,
                depthMap: depthImage,
                imageSize: imageSize,
                depthValues: depthValues
            )

            processingState = .generatingMesh

            // Step 3: Generate displacement mesh
            logger.info("⏳ Step 3/4: Generating displacement mesh...")
            let aspectRatio = Float(cgImage.width) / Float(cgImage.height)
            logger.info("📊 Aspect ratio: \(aspectRatio)")
            meshResource = try meshGenerator.generateMesh(
                depthValues: depthValues,
                imageAspectRatio: aspectRatio
            )
            logger.info("✅ Mesh generated successfully")

            // Step 4: Create texture from original image
            logger.info("⏳ Step 4/4: Creating texture resource...")
            photoTexture = try await TextureResource(image: cgImage, options: .init(semantic: .color))
            logger.info("✅ Texture created successfully")

            processingState = .ready
            logger.info("🎉 Processing complete! Ready to view in immersive space.")

        } catch {
            logger.error("❌ Processing failed: \(error.localizedDescription)")
            processingState = .error(error.localizedDescription)
        }
    }

    /// Reset state to allow selecting a new photo
    func reset() {
        logger.info("🔄 Resetting state...")
        processingState = .idle
        spatialPhotoData = nil
        meshResource = nil
        photoTexture = nil
        showImmersiveSpace = false
    }
}
