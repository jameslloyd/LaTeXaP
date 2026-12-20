import AppKit
import PDFKit
import SwiftUI

public final class InteractivePDFView: PDFView {
    public var onBackwardSyncClick: ((Int, CGPoint, CGFloat) -> Void)?

    public override func mouseDown(with event: NSEvent) {
        // Command-Click or Double-Click triggers backward SyncTeX jump to source line
        if event.modifierFlags.contains(.command) || event.clickCount == 2 {
            let viewPoint = convert(event.locationInWindow, from: nil)
            if let page = page(for: viewPoint, nearest: true),
               let doc = document {
                let pageIndex = doc.index(for: page) // 0-based
                let pagePoint = convert(viewPoint, to: page)
                let bounds = page.bounds(for: .mediaBox)
                onBackwardSyncClick?(pageIndex + 1, pagePoint, bounds.height)
                if event.modifierFlags.contains(.command) {
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }
}

public struct PDFPreviewContainer: NSViewRepresentable {
    public let pdfURL: URL?
    public let pdfDocument: PDFDocument?
    public let pdfRevision: Int
    @Binding public var forwardSyncBox: SyncTeXBox?
    @Binding public var zoomScale: CGFloat
    @Binding public var autoScales: Bool
    public var onBackwardSync: (Int, Double, Double) -> Void

    public init(
        pdfURL: URL?,
        pdfDocument: PDFDocument? = nil,
        pdfRevision: Int,
        forwardSyncBox: Binding<SyncTeXBox?>,
        zoomScale: Binding<CGFloat>,
        autoScales: Binding<Bool> = .constant(false),
        onBackwardSync: @escaping (Int, Double, Double) -> Void
    ) {
        self.pdfURL = pdfURL
        self.pdfDocument = pdfDocument
        self.pdfRevision = pdfRevision
        self._forwardSyncBox = forwardSyncBox
        self._zoomScale = zoomScale
        self._autoScales = autoScales
        self.onBackwardSync = onBackwardSync
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> InteractivePDFView {
        let pdfView = InteractivePDFView()
        pdfView.minScaleFactor = DocumentViewModel.minPDFZoomScale
        pdfView.maxScaleFactor = DocumentViewModel.maxPDFZoomScale
        pdfView.autoScales = autoScales
        if !autoScales {
            pdfView.scaleFactor = min(
                DocumentViewModel.maxPDFZoomScale,
                max(DocumentViewModel.minPDFZoomScale, zoomScale)
            )
        }
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor.underPageBackgroundColor

        context.coordinator.observeScaleChanges(of: pdfView)

        pdfView.onBackwardSyncClick = { pageNumber, pagePoint, pageHeight in
            // Convert bottom-left PDFKit pagePoint to top-left SyncTeX coordinates
            let xPt = Double(pagePoint.x)
            let yTopPt = Double(pageHeight - pagePoint.y)
            onBackwardSync(pageNumber, xPt, yTopPt)
        }

        return pdfView
    }

    public func updateNSView(_ pdfView: InteractivePDFView, context: Context) {
        pdfView.onBackwardSyncClick = { pageNumber, pagePoint, pageHeight in
            let xPt = Double(pagePoint.x)
            let yTopPt = Double(pageHeight - pagePoint.y)
            onBackwardSync(pageNumber, xPt, yTopPt)
        }

        let coordinator = context.coordinator
        coordinator.onPDFViewScaleChanged = { newScale, newAutoScales in
            let clamped = min(
                DocumentViewModel.maxPDFZoomScale,
                max(DocumentViewModel.minPDFZoomScale, newScale)
            )
            if self.autoScales != newAutoScales {
                self.autoScales = newAutoScales
            }
            if abs(self.zoomScale - clamped) > 0.005 {
                self.zoomScale = clamped
            }
        }

        if coordinator.lastLoadedRevision != pdfRevision, (pdfDocument != nil || pdfURL != nil) {
            // Preserve current scroll position & page across live rebuilds
            let previousPageIndex: Int? = {
                guard let currentDoc = pdfView.document,
                      let currentPage = pdfView.currentPage else { return nil }
                return currentDoc.index(for: currentPage)
            }()
            let previousScrollOrigin = pdfView.documentView?.enclosingScrollView?.contentView.bounds.origin

            let resolvedDoc = pdfDocument ?? pdfURL.flatMap { PDFDocument(url: $0) }
            if let newDoc = resolvedDoc {
                coordinator.isApplyingProgrammaticZoom = true
                pdfView.document = newDoc
                if autoScales {
                    pdfView.autoScales = true
                } else {
                    pdfView.autoScales = false
                    pdfView.scaleFactor = min(
                        DocumentViewModel.maxPDFZoomScale,
                        max(DocumentViewModel.minPDFZoomScale, zoomScale)
                    )
                }
                coordinator.isApplyingProgrammaticZoom = false
                coordinator.lastLoadedRevision = pdfRevision

                if let prevIdx = previousPageIndex, prevIdx < newDoc.pageCount, let targetPage = newDoc.page(at: prevIdx) {
                    pdfView.go(to: targetPage)
                }
                if let origin = previousScrollOrigin,
                   let clipView = pdfView.documentView?.enclosingScrollView?.contentView {
                    clipView.scroll(to: origin)
                    pdfView.enclosingScrollView?.reflectScrolledClipView(clipView)
                }

                if autoScales, pdfView.scaleFactor > 0, abs(pdfView.scaleFactor - zoomScale) > 0.005 {
                    let capturedGen = coordinator.programmaticZoomGeneration
                    DispatchQueue.main.async { [weak pdfView] in
                        guard let pdfView,
                              coordinator.programmaticZoomGeneration == capturedGen,
                              pdfView.autoScales,
                              pdfView.scaleFactor > 0 else { return }
                        let clamped = min(
                            DocumentViewModel.maxPDFZoomScale,
                            max(DocumentViewModel.minPDFZoomScale, pdfView.scaleFactor)
                        )
                        if abs(self.zoomScale - clamped) > 0.005 {
                            self.zoomScale = clamped
                        }
                    }
                }
            }
        }

        if autoScales {
            if !pdfView.autoScales {
                coordinator.programmaticZoomGeneration &+= 1
                coordinator.isApplyingProgrammaticZoom = true
                pdfView.autoScales = true
                coordinator.isApplyingProgrammaticZoom = false

                let capturedGen = coordinator.programmaticZoomGeneration
                DispatchQueue.main.async { [weak pdfView] in
                    guard let pdfView,
                          coordinator.programmaticZoomGeneration == capturedGen,
                          pdfView.autoScales,
                          pdfView.scaleFactor > 0 else { return }
                    let clamped = min(
                        DocumentViewModel.maxPDFZoomScale,
                        max(DocumentViewModel.minPDFZoomScale, pdfView.scaleFactor)
                    )
                    if abs(self.zoomScale - clamped) > 0.005 {
                        self.zoomScale = clamped
                    }
                }
            }
        } else {
            let targetScale = min(
                DocumentViewModel.maxPDFZoomScale,
                max(DocumentViewModel.minPDFZoomScale, zoomScale)
            )
            if pdfView.autoScales || abs(pdfView.scaleFactor - targetScale) > 0.005 {
                coordinator.programmaticZoomGeneration &+= 1
                coordinator.isApplyingProgrammaticZoom = true
                if pdfView.autoScales {
                    pdfView.autoScales = false
                }
                pdfView.scaleFactor = targetScale
                coordinator.isApplyingProgrammaticZoom = false
            }
        }

        if let box = forwardSyncBox, let doc = pdfView.document {
            let pageIndex = max(0, min(doc.pageCount - 1, box.page - 1))
            if let page = doc.page(at: pageIndex) {
                let pageBounds = page.bounds(for: .mediaBox)
                let pdfY = pageBounds.height - CGFloat(box.yTopPt) - CGFloat(box.depthPt)
                let rect = NSRect(
                    x: max(0, CGFloat(box.xPt) - 6),
                    y: max(0, pdfY - 4),
                    width: max(60, CGFloat(box.widthPt) + 12),
                    height: max(18, CGFloat(box.heightPt + box.depthPt) + 8)
                )

                // Remove any previous temporary SyncTeX highlight annotations
                if let oldAnnotation = context.coordinator.activeHighlightAnnotation,
                   let oldPage = context.coordinator.activeHighlightPage {
                    oldPage.removeAnnotation(oldAnnotation)
                }

                let highlight = PDFAnnotation(bounds: rect, forType: .highlight, withProperties: nil)
                highlight.color = NSColor.systemYellow.withAlphaComponent(0.55)
                page.addAnnotation(highlight)
                context.coordinator.activeHighlightAnnotation = highlight
                context.coordinator.activeHighlightPage = page

                // Expand the scroll destination rect with vertical reading context so jumping to a line
                // brings that point comfortably away from the top/bottom viewport edge without micro-jittering
                // when moving between adjacent lines already inside the comfortable middle of the page.
                let contextMargin = min(110, pageBounds.height * 0.18)
                let paddedScrollRect = rect
                    .insetBy(dx: 0, dy: -contextMargin)
                    .intersection(pageBounds)
                pdfView.go(to: paddedScrollRect.isNull ? rect : paddedScrollRect, on: page)

                DispatchQueue.main.async {
                    self.forwardSyncBox = nil
                }

                // Fade/remove temporary highlight after 1.8 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    if context.coordinator.activeHighlightAnnotation === highlight {
                        page.removeAnnotation(highlight)
                        context.coordinator.activeHighlightAnnotation = nil
                    }
                }
            }
        }
    }

    public final class Coordinator {
        var lastLoadedRevision: Int = -1
        var activeHighlightAnnotation: PDFAnnotation?
        weak var activeHighlightPage: PDFPage?
        var isApplyingProgrammaticZoom: Bool = false
        var programmaticZoomGeneration: Int = 0
        var onPDFViewScaleChanged: ((CGFloat, Bool) -> Void)?
        private var scaleObserver: NSObjectProtocol?

        func observeScaleChanges(of pdfView: PDFView) {
            if let existing = scaleObserver {
                NotificationCenter.default.removeObserver(existing)
            }
            scaleObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewScaleChanged,
                object: pdfView,
                queue: .main
            ) { [weak self, weak pdfView] _ in
                guard let self, !self.isApplyingProgrammaticZoom else { return }
                let capturedGen = self.programmaticZoomGeneration
                DispatchQueue.main.async { [weak self, weak pdfView] in
                    guard let self,
                          let pdfView,
                          !self.isApplyingProgrammaticZoom,
                          self.programmaticZoomGeneration == capturedGen,
                          pdfView.scaleFactor > 0 else { return }
                    self.onPDFViewScaleChanged?(pdfView.scaleFactor, pdfView.autoScales)
                }
            }
        }

        deinit {
            if let observer = scaleObserver {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }
}
