//
//  PhotoPickerView.swift
//  spatial-photo
//

import SwiftUI
import UniformTypeIdentifiers

/// View for selecting and previewing photos before spatial conversion
struct PhotoPickerView: View {
    @Environment(SpatialPhotoViewModel.self) private var viewModel
    @State private var showFilePicker = false

    var body: some View {
        VStack(spacing: 30) {
            Text("Spatial Photo")
                .font(.extraLargeTitle)

            Text("Transform any photo into an immersive 3D experience")
                .font(.title3)
                .foregroundStyle(.secondary)

            Spacer()

            contentForState

            Spacer()
        }
        .padding(40)
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.jpeg, .png, .heic],
            allowsMultipleSelection: false
        ) { result in
            handleFileSelection(result)
        }
    }

    @ViewBuilder
    private var contentForState: some View {
        switch viewModel.processingState {
        case .idle:
            selectImageButton

        case .loadingImage:
            ProgressView("Loading image...")
                .controlSize(.large)

        case .processingDepth:
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("Generating depth map...")
                    .font(.headline)
                Text("Using AI to understand the scene depth")
                    .foregroundStyle(.secondary)
            }

        case .generatingMesh:
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("Creating 3D mesh...")
                    .font(.headline)
            }

        case .ready:
            readyView

        case .error(let message):
            errorView(message: message)
        }
    }

    private var selectImageButton: some View {
        VStack(spacing: 20) {
            Button {
                showFilePicker = true
            } label: {
                Label("Select Photo", systemImage: "photo.on.rectangle.angled")
                    .font(.title2)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Text("or")
                .foregroundStyle(.secondary)

            Button {
                loadSamplePhoto()
            } label: {
                Label("Try Sample Photo", systemImage: "photo.fill")
                    .font(.title3)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func loadSamplePhoto() {
        // Load the bundled hiking-daintree.jpg test image
        guard let sampleURL = Bundle.main.url(forResource: "hiking-daintree", withExtension: "jpg") else {
            viewModel.processingState = .error("Sample photo not found in bundle")
            return
        }

        Task {
            await viewModel.processImage(from: sampleURL)
        }
    }

    private var readyView: some View {
        VStack(spacing: 24) {
            if let data = viewModel.spatialPhotoData {
                // Preview images
                HStack(spacing: 20) {
                    VStack {
                        Image(decorative: data.originalImage, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 250)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("Original")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    VStack {
                        Image(decorative: data.depthMap, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 250)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("Depth Map")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 16) {
                Button {
                    viewModel.showImmersiveSpace = true
                } label: {
                    Label("View in Space", systemImage: "visionpro")
                        .font(.title3)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.immersiveSpaceIsShown)

                Button("Select Another") {
                    viewModel.reset()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.red)

            Text("Something went wrong")
                .font(.title2)

            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Try Again") {
                viewModel.reset()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                await viewModel.processImage(from: url)
            }
        case .failure(let error):
            viewModel.processingState = .error(error.localizedDescription)
        }
    }
}

#Preview(windowStyle: .automatic) {
    PhotoPickerView()
        .environment(SpatialPhotoViewModel())
}
