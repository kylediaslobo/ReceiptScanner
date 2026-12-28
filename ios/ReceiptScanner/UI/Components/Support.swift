import SwiftUI
import UIKit

/// The system share sheet for one file. `onComplete` reports whether the file was actually sent or saved.
struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    let onComplete: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in onComplete(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// A file waiting for the share sheet.
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Where a receipt photo comes from: still on the phone, or already in storage.
enum PhotoSource {
    case local(UIImage)
    case stored(path: String)
}

/// Loads and shows a photo from storage, with a spinner while it downloads.
struct StoredImageView: View {
    let path: String
    var contentMode: ContentMode = .fit

    @EnvironmentObject private var app: AppModel
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Image(systemName: "photo")
                    .font(.title)
                    .foregroundStyle(Theme.onGroundMuted)
            } else {
                ProgressView()
            }
        }
        .task(id: path) {
            do {
                let data = try await app.api.downloadImage(path: path)
                image = UIImage(data: data)
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }
}

/// The receipt photo, full screen, with pinch to zoom.
struct PhotoViewer: View {
    let source: PhotoSource
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                photo
                    .scaleEffect(min(max(zoom * pinch, 1), 5))
                    .gesture(
                        MagnificationGesture()
                            .onChanged { pinch = $0 }
                            .onEnded { value in
                                zoom = min(max(zoom * value, 1), 5)
                                pinch = 1
                            }
                    )
            }
            .navigationTitle("Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var photo: some View {
        switch source {
        case .local(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        case .stored(let path):
            StoredImageView(path: path)
        }
    }
}

/// A short message that shows for a few seconds and then clears itself. Draws nothing while `message` is nil.
struct ToastLabel: View {
    @Binding var message: String?

    var body: some View {
        ZStack {
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ground)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Theme.onGround, in: RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity)
                    .task(id: message) {
                        try? await Task.sleep(nanoseconds: 3_500_000_000)
                        if !Task.isCancelled { self.message = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message)
    }
}

extension View {
    /// Shows `message` briefly above the bottom of the screen, then clears it.
    func toast(_ message: Binding<String?>) -> some View {
        overlay(alignment: .bottom) {
            ToastLabel(message: message)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }
}
