//
//  SpatialPhotoMeshGenerator.swift
//  spatial-photo
//

import RealityKit
import simd
import os.log

private let logger = Logger(subsystem: "spatial-photo", category: "MeshGenerator")

/// Generates displacement meshes from depth data for spatial photo display
class SpatialPhotoMeshGenerator {
    /// Vertex structure for the displacement mesh
    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var texCoord: SIMD2<Float>
    }

    /// Grid resolution for the mesh
    let gridWidth: Int
    let gridHeight: Int

    /// How much depth affects vertex displacement (in meters)
    let displacementScale: Float

    /// Initialize the mesh generator
    /// - Parameters:
    ///   - gridWidth: Number of vertices horizontally
    ///   - gridHeight: Number of vertices vertically
    ///   - displacementScale: Maximum depth displacement in meters
    init(gridWidth: Int = 256, gridHeight: Int = 192, displacementScale: Float = 0.5) {
        self.gridWidth = gridWidth
        self.gridHeight = gridHeight
        self.displacementScale = displacementScale
        logger.info("🔧 MeshGenerator initialized: \(gridWidth)x\(gridHeight) grid, \(displacementScale)m displacement")
    }

    /// Generate a displacement mesh from depth values
    /// - Parameters:
    ///   - depthValues: 2D array of normalized depth values (0-1)
    ///   - imageAspectRatio: Width/height ratio of the original image
    /// - Returns: MeshResource suitable for RealityKit rendering
    func generateMesh(
        depthValues: [[Float]],
        imageAspectRatio: Float
    ) throws -> MeshResource {
        logger.info("⏳ Generating mesh from depth values...")
        logger.info("📊 Depth map size: \(depthValues.first?.count ?? 0)x\(depthValues.count)")
        logger.info("📊 Aspect ratio: \(imageAspectRatio)")

        // Calculate mesh dimensions (1 meter width, proportional height)
        let meshWidth: Float = 1.0
        let meshHeight = meshWidth / imageAspectRatio
        logger.info("📊 Mesh dimensions: \(meshWidth)m x \(meshHeight)m")

        let vertexCount = gridWidth * gridHeight
        let indexCount = (gridWidth - 1) * (gridHeight - 1) * 6 // 2 triangles per quad
        logger.info("📊 Vertices: \(vertexCount), Indices: \(indexCount)")

        // Define vertex attributes layout
        var descriptor = MeshDescriptor(name: "SpatialPhotoMesh")

        // Generate vertex positions with depth displacement
        var positions: [SIMD3<Float>] = []
        var textureCoords: [SIMD2<Float>] = []

        positions.reserveCapacity(vertexCount)
        textureCoords.reserveCapacity(vertexCount)

        logger.info("⏳ Generating vertex positions...")
        for y in 0..<gridHeight {
            for x in 0..<gridWidth {
                // UV coordinates (0-1)
                let u = Float(x) / Float(gridWidth - 1)
                let v = Float(y) / Float(gridHeight - 1)

                // Sample depth value with bilinear interpolation
                // Depth array is stored top-to-bottom matching the original image
                let depth = sampleDepth(depthValues: depthValues, u: u, v: v)

                // Position: centered on origin, displaced by depth (towards viewer)
                let px = (u - 0.5) * meshWidth
                let py = (0.5 - v) * meshHeight // Flip Y for image coordinates
                let pz = depth * displacementScale

                positions.append(SIMD3<Float>(px, py, pz))
                // Flip V coordinate for texture to match image orientation
                textureCoords.append(SIMD2<Float>(u, 1.0 - v))
            }
        }

        // Generate triangle indices
        logger.info("⏳ Generating triangle indices...")
        var indices: [UInt32] = []
        indices.reserveCapacity(indexCount)

        for y in 0..<(gridHeight - 1) {
            for x in 0..<(gridWidth - 1) {
                let topLeft = UInt32(y * gridWidth + x)
                let topRight = topLeft + 1
                let bottomLeft = topLeft + UInt32(gridWidth)
                let bottomRight = bottomLeft + 1

                // First triangle (counter-clockwise)
                indices.append(topLeft)
                indices.append(bottomLeft)
                indices.append(topRight)

                // Second triangle (counter-clockwise)
                indices.append(topRight)
                indices.append(bottomLeft)
                indices.append(bottomRight)
            }
        }

        // Calculate normals from positions
        logger.info("⏳ Calculating normals...")
        let normals = calculateNormals(positions: positions, indices: indices)

        // Set mesh descriptor data
        logger.info("⏳ Building mesh descriptor...")
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.textureCoordinates = MeshBuffer(textureCoords)
        descriptor.primitives = .triangles(indices)

        logger.info("⏳ Generating MeshResource...")
        let mesh = try MeshResource.generate(from: [descriptor])
        logger.info("✅ Mesh generated successfully")

        return mesh
    }

    /// Sample depth value with bilinear interpolation
    private func sampleDepth(depthValues: [[Float]], u: Float, v: Float) -> Float {
        let depthHeight = depthValues.count
        guard depthHeight > 0 else { return 0 }
        let depthWidth = depthValues[0].count
        guard depthWidth > 0 else { return 0 }

        let x = u * Float(depthWidth - 1)
        let y = v * Float(depthHeight - 1)

        let x0 = min(Int(x), depthWidth - 1)
        let y0 = min(Int(y), depthHeight - 1)
        let x1 = min(x0 + 1, depthWidth - 1)
        let y1 = min(y0 + 1, depthHeight - 1)

        let xFrac = x - Float(x0)
        let yFrac = y - Float(y0)

        // Bilinear interpolation
        let top = depthValues[y0][x0] * (1 - xFrac) + depthValues[y0][x1] * xFrac
        let bottom = depthValues[y1][x0] * (1 - xFrac) + depthValues[y1][x1] * xFrac

        return top * (1 - yFrac) + bottom * yFrac
    }

    /// Calculate vertex normals from mesh geometry
    private func calculateNormals(positions: [SIMD3<Float>], indices: [UInt32]) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)

        // Accumulate face normals for each vertex
        for i in stride(from: 0, to: indices.count, by: 3) {
            let i0 = Int(indices[i])
            let i1 = Int(indices[i + 1])
            let i2 = Int(indices[i + 2])

            let p0 = positions[i0]
            let p1 = positions[i1]
            let p2 = positions[i2]

            let edge1 = p1 - p0
            let edge2 = p2 - p0
            let faceNormal = cross(edge1, edge2)

            normals[i0] += faceNormal
            normals[i1] += faceNormal
            normals[i2] += faceNormal
        }

        // Normalize all normals
        for i in 0..<normals.count {
            let length = simd_length(normals[i])
            if length > 0 {
                normals[i] = normals[i] / length
            } else {
                normals[i] = SIMD3<Float>(0, 0, 1) // Default forward-facing
            }
        }

        return normals
    }
}
