import { useEffect, useRef, useState } from "react";
import * as pdfjsLib from "pdfjs-dist";
import { ZoomIn, ZoomOut, RotateCcw } from "lucide-react";
import type { SyncTeXBox } from "../types";

pdfjsLib.GlobalWorkerOptions.workerSrc = new URL(
  "pdfjs-dist/build/pdf.worker.min.mjs",
  import.meta.url
).toString();

interface PdfPreviewProps {
  pdfBase64: string | null;
  isCompiling: boolean;
  highlightBox: SyncTeXBox | null;
  onBackwardSync: (page: number, xPt: number, yPt: number) => void;
}

interface RenderedPageMeta {
  pageNumber: number;
  widthPt: number;
  heightPt: number;
}

function base64ToUint8Array(base64: string): Uint8Array {
  const binary = atob(base64);
  const len = binary.length;
  const bytes = new Uint8Array(len);
  for (let i = 0; i < len; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

export function PdfPreview({
  pdfBase64,
  isCompiling,
  highlightBox,
  onBackwardSync,
}: PdfPreviewProps) {
  const [zoom, setZoom] = useState(1.15);
  const [pages, setPages] = useState<RenderedPageMeta[]>([]);
  const [renderError, setRenderError] = useState<string | null>(null);
  const canvasRefs = useRef<Map<number, HTMLCanvasElement>>(new Map());
  const pageWrapRefs = useRef<Map<number, HTMLDivElement>>(new Map());

  useEffect(() => {
    if (!pdfBase64) {
      setPages([]);
      return;
    }

    let cancelled = false;
    let loadingTask: pdfjsLib.PDFDocumentLoadingTask | null = null;

    async function renderAllPages() {
      try {
        setRenderError(null);
        const data = base64ToUint8Array(pdfBase64!);
        loadingTask = pdfjsLib.getDocument({ data });
        const pdfDoc = await loadingTask.promise;
        if (cancelled) return;

        const metas: RenderedPageMeta[] = [];
        for (let p = 1; p <= pdfDoc.numPages; p++) {
          const page = await pdfDoc.getPage(p);
          const vp = page.getViewport({ scale: 1.0 });
          metas.push({
            pageNumber: p,
            widthPt: vp.width,
            heightPt: vp.height,
          });
        }
        if (cancelled) return;
        setPages(metas);

        // Wait one animation frame for canvas elements to mount
        await new Promise((r) => requestAnimationFrame(r));
        if (cancelled) return;

        const dpr = window.devicePixelRatio || 1;
        for (const meta of metas) {
          if (cancelled) return;
          const canvas = canvasRefs.current.get(meta.pageNumber);
          if (!canvas) continue;
          const page = await pdfDoc.getPage(meta.pageNumber);
          const viewport = page.getViewport({ scale: zoom * dpr });
          canvas.width = Math.floor(viewport.width);
          canvas.height = Math.floor(viewport.height);
          canvas.style.width = `${Math.floor(meta.widthPt * zoom)}px`;
          canvas.style.height = `${Math.floor(meta.heightPt * zoom)}px`;

          const ctx = canvas.getContext("2d");
          if (!ctx) continue;
          await page.render({ canvas, canvasContext: ctx, viewport }).promise;
        }
      } catch (err) {
        if (!cancelled) {
          setRenderError(
            err instanceof Error ? err.message : "Failed to render PDF preview."
          );
        }
      }
    }

    void renderAllPages();
    return () => {
      cancelled = true;
      if (loadingTask) {
        void loadingTask.destroy();
      }
    };
  }, [pdfBase64, zoom]);

  // Smooth scroll to forward-synced page
  useEffect(() => {
    if (!highlightBox) return;
    const el = pageWrapRefs.current.get(highlightBox.page);
    if (el) {
      el.scrollIntoView({ behavior: "smooth", block: "center" });
    }
  }, [highlightBox]);

  return (
    <div className="pdf-pane">
      <div className="pane-header">
        <span className="pane-title">
          Live PDF Preview {pages.length > 0 ? `(${pages.length} ${pages.length === 1 ? "page" : "pages"})` : ""}
        </span>
        <div className="pane-actions">
          <span className="hint-chip" title="Hold Ctrl (Windows) or Cmd (macOS) and click any line in the PDF to jump to source">
            Ctrl+Click = SyncTeX
          </span>
          <button
            type="button"
            className="icon-btn"
            aria-label="Zoom out"
            onClick={() => setZoom((z) => Math.max(0.5, Number((z - 0.15).toFixed(2))))}
          >
            <ZoomOut size={14} />
          </button>
          <span className="zoom-label">{Math.round(zoom * 100)}%</span>
          <button
            type="button"
            className="icon-btn"
            aria-label="Zoom in"
            onClick={() => setZoom((z) => Math.min(2.5, Number((z + 0.15).toFixed(2))))}
          >
            <ZoomIn size={14} />
          </button>
          <button
            type="button"
            className="icon-btn"
            aria-label="Reset zoom"
            onClick={() => setZoom(1.15)}
          >
            <RotateCcw size={14} />
          </button>
        </div>
      </div>

      <div className="pdf-stage scroller">
        {renderError ? (
          <div className="empty-preview error-text">{renderError}</div>
        ) : !pdfBase64 ? (
          <div className="empty-preview">
            {isCompiling
              ? "Compiling with Tectonic..."
              : "Press Compile (Ctrl+B) to render your LaTeX document."}
          </div>
        ) : (
          pages.map((meta) => {
            const pageW = meta.widthPt * zoom;
            const pageH = meta.heightPt * zoom;
            const showHighlight =
              highlightBox && highlightBox.page === meta.pageNumber;

            return (
              <div
                key={meta.pageNumber}
                ref={(el) => {
                  if (el) pageWrapRefs.current.set(meta.pageNumber, el);
                  else pageWrapRefs.current.delete(meta.pageNumber);
                }}
                className="pdf-page-sheet"
                style={{ width: `${Math.floor(pageW)}px`, height: `${Math.floor(pageH)}px` }}
                onClick={(e) => {
                  if (!e.ctrlKey && !e.metaKey) return;
                  const rect = e.currentTarget.getBoundingClientRect();
                  const xPt = (e.clientX - rect.left) / zoom;
                  const yPt = (e.clientY - rect.top) / zoom;
                  onBackwardSync(meta.pageNumber, xPt, yPt);
                }}
                onDoubleClick={(e) => {
                  const rect = e.currentTarget.getBoundingClientRect();
                  const xPt = (e.clientX - rect.left) / zoom;
                  const yPt = (e.clientY - rect.top) / zoom;
                  onBackwardSync(meta.pageNumber, xPt, yPt);
                }}
              >
                <canvas
                  ref={(el) => {
                    if (el) canvasRefs.current.set(meta.pageNumber, el);
                    else canvasRefs.current.delete(meta.pageNumber);
                  }}
                />
                {showHighlight && (
                  <div
                    className="synctex-highlight"
                    style={{
                      left: `${Math.max(0, highlightBox.x * zoom - 4)}px`,
                      top: `${Math.max(0, highlightBox.y * zoom - 2)}px`,
                      width: `${Math.min(pageW, highlightBox.width * zoom + 8)}px`,
                      height: `${Math.max(18, highlightBox.height * zoom + 4)}px`,
                    }}
                  />
                )}
              </div>
            );
          })
        )}
      </div>
    </div>
  );
}
