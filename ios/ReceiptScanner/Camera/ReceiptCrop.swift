import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// Finds the receipt in a photo that has already been taken, cuts it out and straightens it.
///
/// This is what the document scanner used to do while the camera was open. Doing it afterwards
/// keeps the crop without the scanner's habit of taking photos by itself.
enum ReceiptCrop {
    /// How sure Vision has to be that it found a document, from 0 to 1.
    static let minimumConfidence: Float = 0.6
    /// The smallest share of the photo a receipt may fill. Anything smaller is more likely a
    /// label or a card in the background than the receipt.
    static let minimumCoverage: CGFloat = 0.06

    /// Corners of the receipt, as fractions of the photo's width and height, origin bottom left.
    struct Corners: Equatable {
        var topLeft: CGPoint
        var topRight: CGPoint
        var bottomRight: CGPoint
        var bottomLeft: CGPoint

        /// The share of the photo inside the four corners, from 0 to 1.
        var coverage: CGFloat {
            let points = [topLeft, topRight, bottomRight, bottomLeft]
            var doubled: CGFloat = 0
            for index in points.indices {
                let next = points[(index + 1) % points.count]
                doubled += points[index].x * next.y - next.x * points[index].y
            }
            return abs(doubled) / 2
        }
    }

    /// The cropped receipt, or nil when no receipt was found clearly enough. Runs off the main thread.
    static func cropped(_ photo: UIImage) async -> UIImage? {
        #if targetEnvironment(simulator)
        // A simulator's Vision finds "receipts" that aren't there, so the photo is left whole.
        return nil
        #else
        return await Task.detached(priority: .userInitiated) { cropNow(photo) }.value
        #endif
    }

    static func shouldCrop(confidence: Float, corners: Corners) -> Bool {
        confidence >= minimumConfidence && corners.coverage >= minimumCoverage
    }

    /// The same as `cropped`, on the calling thread.
    static func cropNow(_ photo: UIImage) -> UIImage? {
        // Vision and Core Image work on the raw pixels, so turn the photo upright first.
        guard let upright = ImageProcessing.upright(photo, maxEdge: 3000).cgImage,
              let finding = try? find(in: upright),
              shouldCrop(confidence: finding.confidence, corners: finding.corners)
        else { return nil }
        return straighten(upright, corners: finding.corners)
    }

    struct Finding {
        let confidence: Float
        let corners: Corners
    }

    /// Where Vision sees a document in the image, if anywhere. Throws when Vision itself can't run.
    static func find(in image: CGImage) throws -> Finding? {
        let request = VNDetectDocumentSegmentationRequest()
        #if targetEnvironment(simulator)
        // A simulator on a build machine has no graphics chip for Vision to use.
        request.usesCPUOnly = true
        #endif
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        guard let found = request.results?.first else { return nil }
        return Finding(
            confidence: found.confidence,
            corners: Corners(
                topLeft: found.topLeft,
                topRight: found.topRight,
                bottomRight: found.bottomRight,
                bottomLeft: found.bottomLeft
            )
        )
    }

    /// Cuts out the area inside `corners` and flattens it into a rectangle.
    static func straighten(_ image: CGImage, corners: Corners) -> UIImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        func pixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * width, y: point.y * height) }

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = CIImage(cgImage: image)
        filter.topLeft = pixels(corners.topLeft)
        filter.topRight = pixels(corners.topRight)
        filter.bottomRight = pixels(corners.bottomRight)
        filter.bottomLeft = pixels(corners.bottomLeft)

        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard !extent.isInfinite, extent.width >= 1, extent.height >= 1,
              let result = CIContext().createCGImage(output, from: extent)
        else { return nil }
        return UIImage(cgImage: result)
    }
}
