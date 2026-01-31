//
//  ImageLoader.swift
//  spatial-photo
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import os.log

private let logger = Logger(subsystem: "spatial-photo", category: "ImageLoader")

/// Actor for thread-safe image loading with security-scoped resource access
actor ImageLoader {
    /// Supported image file types
    static let supportedTypes: [UTType] = [.jpeg, .png, .heic, .heif]

    /// Maximum image dimension to prevent memory issues
    private let maxDimension: CGFloat = 4096

    /// Load an image from a file URL
    /// - Parameter url: The file URL to load from (may be security-scoped)
    /// - Returns: CGImage loaded from the file
    func loadImage(from url: URL) async throws -> CGImage {
        logger.info("📂 Loading image from: \(url.lastPathComponent)")

        // Start security-scoped resource access for files from document picker
        let accessGranted = url.startAccessingSecurityScopedResource()
        logger.info("🔐 Security-scoped access: \(accessGranted ? "granted" : "not needed")")

        defer {
            if accessGranted {
                url.stopAccessingSecurityScopedResource()
                logger.info("🔐 Security-scoped access released")
            }
        }

        // Check file exists
        guard FileManager.default.fileExists(atPath: url.path) else {
            logger.error("❌ File does not exist: \(url.path)")
            throw ImageLoadError.invalidImage
        }

        // Create image source from URL
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            logger.error("❌ Failed to create image source")
            throw ImageLoadError.invalidImage
        }

        // Get image count
        let imageCount = CGImageSourceGetCount(imageSource)
        logger.info("📊 Image source contains \(imageCount) image(s)")

        // Get image type
        if let utType = CGImageSourceGetType(imageSource) {
            logger.info("📊 Image type: \(utType as String)")
        }

        // Get image properties to check dimensions
        guard let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any] else {
            logger.error("❌ Failed to get image properties")
            throw ImageLoadError.invalidImage
        }

        guard let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else {
            logger.error("❌ Failed to get image dimensions from properties")
            throw ImageLoadError.invalidImage
        }

        logger.info("📊 Original dimensions: \(Int(width))x\(Int(height))")

        // Log additional properties
        if let colorModel = properties[kCGImagePropertyColorModel] as? String {
            logger.info("📊 Color model: \(colorModel)")
        }
        if let depth = properties[kCGImagePropertyDepth] as? Int {
            logger.info("📊 Bit depth: \(depth)")
        }
        if let orientation = properties[kCGImagePropertyOrientation] as? Int {
            logger.info("📊 Orientation: \(orientation)")
        }

        // Determine if we need to downsample
        let maxSourceDimension = max(width, height)
        var options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldAllowFloat: true
        ]

        if maxSourceDimension > maxDimension {
            // Downsample large images
            let scale = maxDimension / maxSourceDimension
            let targetWidth = width * scale
            let targetHeight = height * scale
            logger.info("📐 Downsampling to: \(Int(targetWidth))x\(Int(targetHeight))")

            options[kCGImageSourceThumbnailMaxPixelSize] = max(targetWidth, targetHeight)
            options[kCGImageSourceCreateThumbnailFromImageAlways] = true
            options[kCGImageSourceCreateThumbnailWithTransform] = true

            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
                logger.error("❌ Failed to create thumbnail")
                throw ImageLoadError.invalidImage
            }
            logger.info("✅ Thumbnail created: \(thumbnail.width)x\(thumbnail.height)")
            return thumbnail
        }

        // Load full image
        logger.info("⏳ Loading full resolution image...")
        guard let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, options as CFDictionary) else {
            logger.error("❌ Failed to create CGImage")
            throw ImageLoadError.invalidImage
        }

        logger.info("✅ Image loaded: \(cgImage.width)x\(cgImage.height), bpp: \(cgImage.bitsPerPixel), bpc: \(cgImage.bitsPerComponent)")
        if let colorSpace = cgImage.colorSpace {
            logger.info("📊 Color space: \(colorSpace.name ?? "unknown" as CFString)")
        }

        return cgImage
    }
}

/// Errors that can occur during image loading
enum ImageLoadError: LocalizedError {
    case accessDenied
    case invalidImage
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Access to the file was denied"
        case .invalidImage:
            return "The file could not be read as an image"
        case .unsupportedFormat:
            return "The image format is not supported"
        }
    }
}
