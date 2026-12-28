import SwiftUI
import UIKit

/// The system camera. It takes a photo only when the shutter is pressed, then offers Retake or
/// Use Photo. The document scanner it replaced took photos on its own whenever it saw anything
/// rectangular, such as a laptop screen, and that can't be switched off from an app.
/// `ReceiptCrop` does the scanner's cropping afterwards, on the photo that was taken.
/// Hands back the photo, or nil if the camera was cancelled.
struct ReceiptCamera: UIViewControllerRepresentable {
    /// False on the simulator, which has no camera.
    static var isSupported: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.allowsEditing = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}

enum ImageProcessing {
    /// Long edge of uploaded photos. Plenty for reading a receipt, and keeps uploads, storage and image tokens small.
    private static let maxEdge: CGFloat = 1600
    private static let jpegQuality: CGFloat = 0.85

    /// Turns the photo upright, scales it down to `maxEdge` on the long edge and encodes it as a JPEG.
    static func jpegForUpload(_ image: UIImage) -> Data? {
        guard max(image.size.width, image.size.height) > 0 else { return nil }
        return upright(image, maxEdge: maxEdge).jpegData(compressionQuality: jpegQuality)
    }

    /// The photo redrawn the right way up, no longer than `maxEdge` on its long edge. Its pixels
    /// then match what is seen, which Vision and Core Image need.
    static func upright(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let longEdge = max(image.size.width, image.size.height)
        guard longEdge > 0 else { return image }
        let scale = min(1, maxEdge / longEdge)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // Drawing applies the photo's orientation, so the result is always upright.
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
