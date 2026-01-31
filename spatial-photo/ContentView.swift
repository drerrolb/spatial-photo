//
//  ContentView.swift
//  spatial-photo
//
//  Created by Errol Brandt on 31/1/2026.
//

import SwiftUI
import RealityKit

struct ContentView: View {
    @Environment(SpatialPhotoViewModel.self) private var viewModel
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        PhotoPickerView()
            .onChange(of: viewModel.showImmersiveSpace) { _, shouldShow in
                Task {
                    if shouldShow {
                        let result = await openImmersiveSpace(id: "SpatialPhotoSpace")
                        switch result {
                        case .opened:
                            viewModel.immersiveSpaceIsShown = true
                        case .error, .userCancelled:
                            viewModel.showImmersiveSpace = false
                            viewModel.immersiveSpaceIsShown = false
                        @unknown default:
                            viewModel.showImmersiveSpace = false
                            viewModel.immersiveSpaceIsShown = false
                        }
                    } else if viewModel.immersiveSpaceIsShown {
                        await dismissImmersiveSpace()
                        viewModel.immersiveSpaceIsShown = false
                    }
                }
            }
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(SpatialPhotoViewModel())
}
