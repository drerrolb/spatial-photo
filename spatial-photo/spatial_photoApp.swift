//
//  spatial_photoApp.swift
//  spatial-photo
//
//  Created by Errol Brandt on 31/1/2026.
//

import SwiftUI

@main
struct spatial_photoApp: App {
    @State private var viewModel = SpatialPhotoViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(viewModel)
        }

        ImmersiveSpace(id: "SpatialPhotoSpace") {
            ImmersiveSpaceView()
                .environment(viewModel)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
