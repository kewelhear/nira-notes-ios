import PhotosUI
import SwiftUI
import UIKit
import VisionKit

// MARK: - Photos Library Picker (PHPickerViewController)

struct PhotosLibraryPickerView: UIViewControllerRepresentable {
    let selectionLimit: Int
    let onImagesPicked: ([UIImage]) -> Void
    let onCancel: () -> Void

    init(
        selectionLimit: Int = 10,
        onImagesPicked: @escaping ([UIImage]) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.selectionLimit = selectionLimit
        self.onImagesPicked = onImagesPicked
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagesPicked: onImagesPicked, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = selectionLimit
        config.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onImagesPicked: ([UIImage]) -> Void
        private let onCancel: () -> Void

        init(onImagesPicked: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onImagesPicked = onImagesPicked
            self.onCancel = onCancel
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                DispatchQueue.main.async {
                    self.onCancel()
                }
                return
            }

            let group = DispatchGroup()
            let lock = NSLock()
            var loaded: [(Int, UIImage)] = []

            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                guard provider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        lock.lock()
                        loaded.append((index, image))
                        lock.unlock()
                    }
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                let ordered = loaded.sorted { $0.0 < $1.0 }.map { $0.1 }
                if ordered.isEmpty {
                    self.onCancel()
                } else {
                    self.onImagesPicked(ordered)
                }
            }
        }
    }
}

// MARK: - VisionKit Document Camera Scanner (VNDocumentCameraViewController)

struct DocumentCameraScannerView: UIViewControllerRepresentable {
    let onPagesScanned: ([UIImage]) -> Void
    let onCancel: () -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPagesScanned: onPagesScanned,
            onCancel: onCancel,
            onError: onError
        )
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onPagesScanned: ([UIImage]) -> Void
        private let onCancel: () -> Void
        private let onError: (String) -> Void

        init(
            onPagesScanned: @escaping ([UIImage]) -> Void,
            onCancel: @escaping () -> Void,
            onError: @escaping (String) -> Void
        ) {
            self.onPagesScanned = onPagesScanned
            self.onCancel = onCancel
            self.onError = onError
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            DispatchQueue.main.async {
                self.onCancel()
            }
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            DispatchQueue.main.async {
                self.onError(error.localizedDescription)
            }
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            var images: [UIImage] = []
            images.reserveCapacity(scan.pageCount)
            for pageIndex in 0..<scan.pageCount {
                images.append(scan.imageOfPage(at: pageIndex))
            }

            DispatchQueue.main.async {
                if images.isEmpty {
                    self.onCancel()
                } else {
                    self.onPagesScanned(images)
                }
            }
        }
    }
}
