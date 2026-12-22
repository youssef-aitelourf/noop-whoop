import SwiftUI
import Vision
import VisionKit

/// Live camera that reports the barcodes it sees. Only used when the scanner is available.
struct BarcodeCameraView: UIViewControllerRepresentable {
    let onRead: (_ digits: String, _ isUPCE: Bool) -> Void
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            // Not while the view is being updated.
            Task { onFailure() }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: BarcodeCameraView

        init(_ parent: BarcodeCameraView) {
            self.parent = parent
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]
        ) {
            addedItems.forEach(read)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            read(item)
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
        ) {
            parent.onFailure()
        }

        private func read(_ item: RecognizedItem) {
            guard case let .barcode(barcode) = item, let digits = barcode.payloadStringValue else { return }
            parent.onRead(digits, barcode.observation.symbology == .upce)
        }
    }
}
