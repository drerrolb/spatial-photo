//
//  ImmersiveSpaceView.swift
//  spatial-photo
//

import SwiftUI
import RealityKit

/// Immersive view displaying the spatial photo with depth displacement
struct ImmersiveSpaceView: View {
    @Environment(SpatialPhotoViewModel.self) private var viewModel

    var body: some View {
        RealityView { content in
            // Create the spatial photo entity when view appears
            guard let meshResource = viewModel.meshResource,
                  let photoTexture = viewModel.photoTexture else {
                return
            }

            // Create unlit material with the photo texture
            var material = UnlitMaterial()
            material.color = .init(texture: .init(photoTexture))

            // Create entity with the displacement mesh
            let photoEntity = ModelEntity(mesh: meshResource, materials: [material])

            // Position the photo in front of the user at eye level
            // 2 meters away, 1.5 meters high (typical seated eye level in VR)
            photoEntity.position = SIMD3<Float>(0, 1.5, -2.0)

            // Add to scene
            content.add(photoEntity)

        } update: { content in
            // Handle updates if mesh or texture changes
            // For now, we recreate the entire view when these change
        }
    }
}

#Preview(immersionStyle: .mixed) {
    ImmersiveSpaceView()
        .environment(SpatialPhotoViewModel())
}
