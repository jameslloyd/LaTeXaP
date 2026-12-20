import { useEffect, useRef, useState } from "react";
import { Crosshair } from "lucide-react";
import * as pdfjsLib from "pdfjs-dist";
import type { SyncTeXBox } from "../types";

pdfjsLib.GlobalWorkerOptions.workerSrc = new URL(
  "pdfjs-dist/build/pdf.worker.min.mjs",
  import.meta.url
).toString();

interface PdfPreviewProps {
  pdfBytes: Uint8Array | null;
  pdfRevision: number;
  isCompiling: boolean;
  fastDraftMode: boolean;
  zoom: number;
  highlightBox: SyncTeXBox | null;
  autoSyncCursor?: boolean;
  onToggleAutoSyncCursor?: () => void;
  onBackwardSync: (page: number, xPt: number, yPt: number) => void;
}

interface RenderedPageMeta {
  pageNumber: number;
  widthPt: number;
  heightPt: number;
}

async function yieldToMainThread(): Promise<void> {
  const g = globalThis as unknown as {
    scheduler?: { yield?: () => Promise<void> };
  };
  if (g.scheduler && typeof g.scheduler.yield === "function") {
    await g.scheduler.yield();
    return;
  }
  await new Promise<void>((resolve) => window.setTimeout(resolve, 0));
}

export function PdfPreview({
  pdfBytes,
  pdfRevision,
  isCompiling,
  fastDraftMode,
  zoom,
  highlightBox,
  autoSyncCursor = false,
  onToggleAutoSyncCursor,
  onBackwardSync,
}: PdfPreviewProps) {
  const [rasterZoom, setRasterZoom] = useState(zoom);
  const [pages, setPages] = useState<RenderedPageMeta[]>([]);
  const [visiblePages, setVisiblePages] = useState<Set<number>>(
    () => new Set([1, 2])
  );
  const [renderError, setRenderError] = useState<string | null>(null);
  const [docToken, setDocToken] = useState(0);

  const stageRef = useRef<HTMLDivElement | null>(null);
  const pdfDocRef = useRef<pdfjsLib.PDFDocumentProxy | null>(null);
  const canvasRefs = useRef<Map<number, HTMLCanvasElement>>(new Map());
  const pageWrapRefs = useRef<Map<number, HTMLDivElement>>(new Map());
  const renderedStampRef = useRef<Map<number, string>>(new Map());
  const activeRenderTasksRef = useRef<Map<number, pdfjsLib.RenderTask>>(
    new Map()
  );

  // Debounce high-DPI canvas re-rasterization while keeping CSS layout scaling instantaneous
  useEffect(() => {
    const timer = window.setTimeout(() => {
      setRasterZoom(zoom);
    }, 140);
    return () => window.clearTimeout(timer);
  }, [zoom]);

  // 1. Load PDFDocumentProxy only when compiled binary bytes change (never on zoom)
  useEffect(() => {
    if (!pdfBytes || pdfBytes.byteLength === 0) {
      for (const task of activeRenderTasksRef.current.values()) {
        task.cancel();
      }
      activeRenderTasksRef.current.clear();
      renderedStampRef.current.clear();
      if (pdfDocRef.current) {
        void pdfDocRef.current.destroy();
        pdfDocRef.current = null;
      }
      setPages([]);
      return;
    }

    let cancelled = false;
    // Clone buffer because PDF.js transfers the ArrayBuffer to its Web Worker
    const workerBufferCopy = pdfBytes.slice();
    const loadingTask = pdfjsLib.getDocument({ data: workerBufferCopy });

    async function loadDocument() {
      try {
        setRenderError(null);
        const doc = await loadingTask.promise;
        if (cancelled) {
          void doc.destroy();
          return;
        }

        // Seed immediate placeholder dimensions from page 1 so above-the-fold paints without waiting for page N
        const firstPage = await doc.getPage(1);
        if (cancelled) {
          void doc.destroy();
          return;
        }
        const firstVp = firstPage.getViewport({ scale: 1.0 });
        const initialMetas: RenderedPageMeta[] = Array.from(
          { length: doc.numPages },
          (_, idx) => ({
            pageNumber: idx + 1,
            widthPt: firstVp.width,
            heightPt: firstVp.height,
          })
        );

        const prevDoc = pdfDocRef.current;
        pdfDocRef.current = doc;
        renderedStampRef.current.clear();
        setPages(initialMetas);
        setDocToken((t) => t + 1);

        if (prevDoc && prevDoc !== doc) {
          void prevDoc.destroy();
        }

        // Resolve exact dimensions for remaining pages in small batches without blocking main thread
        if (doc.numPages > 1) {
          let hasDifferentDimensions = false;
          const exactMetas = [...initialMetas];
          const batchSize = 8;
          for (let start = 2; start <= doc.numPages; start += batchSize) {
            if (cancelled) return;
            const end = Math.min(doc.numPages, start + batchSize - 1);
            const batchPromises: Promise<void>[] = [];
            for (let p = start; p <= end; p++) {
              batchPromises.push(
                doc.getPage(p).then((pg) => {
                  const vp = pg.getViewport({ scale: 1.0 });
                  if (
                    Math.abs(vp.width - firstVp.width) > 0.5 ||
                    Math.abs(vp.height - firstVp.height) > 0.5
                  ) {
                    hasDifferentDimensions = true;
                    exactMetas[p - 1] = {
                      pageNumber: p,
                      widthPt: vp.width,
                      heightPt: vp.height,
                    };
                  }
                })
              );
            }
            await Promise.all(batchPromises);
            if (end < doc.numPages) {
              await yieldToMainThread();
            }
          }
          if (!cancelled && hasDifferentDimensions) {
            setPages(exactMetas);
          }
        }
      } catch (err) {
        if (!cancelled) {
          setRenderError(
            err instanceof Error ? err.message : "Failed to render PDF preview."
          );
        }
      }
    }

    void loadDocument();
    return () => {
      cancelled = true;
      void loadingTask.destroy();
    };
  }, [pdfBytes, pdfRevision]);

  // Clean up PDFDocumentProxy on unmount
  useEffect(() => {
    return () => {
      for (const task of activeRenderTasksRef.current.values()) {
        task.cancel();
      }
      activeRenderTasksRef.current.clear();
      if (pdfDocRef.current) {
        void pdfDocRef.current.destroy();
        pdfDocRef.current = null;
      }
    };
  }, []);

  // 2. Track visible (and near-visible) pages using IntersectionObserver for viewport virtualization
  useEffect(() => {
    const root = stageRef.current;
    if (!root || pages.length === 0) return;

    const observer = new IntersectionObserver(
      (entries) => {
        setVisiblePages((prev) => {
          let mutated = false;
          const next = new Set(prev);
          for (const entry of entries) {
            const rawAttr = (entry.target as HTMLElement).dataset.pageNumber;
            const pageNum = rawAttr ? Number(rawAttr) : NaN;
            if (Number.isNaN(pageNum)) continue;
            if (entry.isIntersecting) {
              if (!next.has(pageNum)) {
                next.add(pageNum);
                mutated = true;
              }
            } else if (next.has(pageNum)) {
              next.delete(pageNum);
              mutated = true;
            }
          }
          return mutated ? next : prev;
        });
      },
      {
        root,
        // Pre-render ~1 page ahead/behind scroll direction so scrolling never hits blank sheets
        rootMargin: "360px 0px",
        threshold: 0.01,
      }
    );

    for (const el of pageWrapRefs.current.values()) {
      observer.observe(el);
    }

    return () => observer.disconnect();
  }, [pages.length, docToken]);

  // 3. Double-buffered rasterization of visible pages only (zero white flicker)
  useEffect(() => {
    const doc = pdfDocRef.current;
    if (!doc || pages.length === 0) return;
    const activeDoc: pdfjsLib.PDFDocumentProxy = doc;

    let cancelled = false;
    const dpr = window.devicePixelRatio || 1;
    const targetScale = rasterZoom * dpr;

    // Prioritize visible pages (and forward-sync target page if any)
    const targetPages: number[] = [];
    for (const p of visiblePages) {
      if (p >= 1 && p <= activeDoc.numPages) {
        targetPages.push(p);
      }
    }
    if (
      highlightBox &&
      highlightBox.page >= 1 &&
      highlightBox.page <= activeDoc.numPages &&
      !targetPages.includes(highlightBox.page)
    ) {
      targetPages.push(highlightBox.page);
    }
    if (targetPages.length === 0 && activeDoc.numPages >= 1) {
      targetPages.push(1);
    }
    targetPages.sort((a, b) => a - b);

    async function renderVisiblePages() {
      for (const pageNum of targetPages) {
        if (cancelled || pdfDocRef.current !== activeDoc) return;
        const stamp = `${docToken}:${targetScale.toFixed(4)}`;
        if (renderedStampRef.current.get(pageNum) === stamp) {
          continue;
        }

        const targetCanvas = canvasRefs.current.get(pageNum);
        if (!targetCanvas) continue;

        const prevTask = activeRenderTasksRef.current.get(pageNum);
        if (prevTask) {
          prevTask.cancel();
          activeRenderTasksRef.current.delete(pageNum);
        }

        try {
          const page = await activeDoc.getPage(pageNum);
          if (cancelled || pdfDocRef.current !== activeDoc) return;

          const viewport = page.getViewport({ scale: targetScale });
          const pixelW = Math.max(1, Math.floor(viewport.width));
          const pixelH = Math.max(1, Math.floor(viewport.height));

          // Render to an offscreen buffer first so the existing canvas stays visible without flashing white
          const offscreen = document.createElement("canvas");
          offscreen.width = pixelW;
          offscreen.height = pixelH;
          const offCtx = offscreen.getContext("2d", { alpha: false });
          if (!offCtx) continue;

          const renderTask = page.render({
            canvas: offscreen,
            canvasContext: offCtx,
            viewport,
          });
          activeRenderTasksRef.current.set(pageNum, renderTask);
          await renderTask.promise;
          activeRenderTasksRef.current.delete(pageNum);

          if (cancelled || pdfDocRef.current !== doc) return;

          const liveCanvas = canvasRefs.current.get(pageNum);
          if (!liveCanvas) continue;
          const liveCtx = liveCanvas.getContext("2d", { alpha: false });
          if (!liveCtx) continue;

          if (liveCanvas.width !== pixelW || liveCanvas.height !== pixelH) {
            liveCanvas.width = pixelW;
            liveCanvas.height = pixelH;
          }
          liveCtx.drawImage(offscreen, 0, 0);
          renderedStampRef.current.set(pageNum, stamp);
        } catch (err) {
          // Ignore normal PDF.js RenderCancelledException when superseded by a newer build/zoom
          const name = (err as { name?: string } | null)?.name;
          if (name !== "RenderingCancelledException" && !cancelled) {
            setRenderError(
              err instanceof Error
                ? err.message
                : "Failed to rasterize PDF page."
            );
          }
        }
      }
    }

    void renderVisiblePages();
    return () => {
      cancelled = true;
    };
  }, [docToken, pages.length, visiblePages, rasterZoom, highlightBox]);

  // Smoothly scroll to the exact vertical point on the forward-synced page
  useEffect(() => {
    if (!highlightBox) return;
    const stage = stageRef.current;
    const el = pageWrapRefs.current.get(highlightBox.page);
    if (!el) return;
    if (!stage) {
      el.scrollIntoView({ behavior: "smooth", block: "center" });
      return;
    }

    const boxTopInStage = el.offsetTop + Math.max(0, highlightBox.y * zoom);
    const boxBottomInStage =
      boxTopInStage + Math.max(20, highlightBox.height * zoom);
    const comfortMargin = Math.min(110, stage.clientHeight * 0.2);
    const isComfortablyVisible =
      boxTopInStage >= stage.scrollTop + comfortMargin &&
      boxBottomInStage <= stage.scrollTop + stage.clientHeight - comfortMargin;

    if (!isComfortablyVisible) {
      const targetTop = Math.max(0, boxTopInStage - stage.clientHeight * 0.35);
      stage.scrollTo({ top: targetTop, behavior: "smooth" });
    }
  }, [highlightBox, zoom]);

  const hasPdf = Boolean(pdfBytes && pdfBytes.byteLength > 0);

  return (
    <div className="pdf-pane">
      <div className="pane-header">
        <span className="pane-title">
          Live PDF Preview{" "}
          {pages.length > 0
            ? `(${pages.length} ${pages.length === 1 ? "page" : "pages"})`
            : ""}
          {fastDraftMode ? " • DRAFT" : ""}
        </span>
        <div className="pane-actions">
          {onToggleAutoSyncCursor && (
            <button
              type="button"
              className={`pane-chip-btn ${autoSyncCursor ? "is-active" : ""}`}
              aria-pressed={autoSyncCursor}
              title="Automatically jump the rendered PDF view to your editor cursor position as you move across lines (Ctrl+Alt+J)"
              onClick={onToggleAutoSyncCursor}
            >
              <Crosshair size={11} aria-hidden="true" />
              <span>Follow Cursor</span>
            </button>
          )}
          <span
            className="hint-chip"
            title="Hold Ctrl (Windows) or Cmd (macOS) and click any line in the PDF to jump to source"
          >
            Ctrl+Click = SyncTeX
          </span>
        </div>
      </div>

      <div ref={stageRef} className="pdf-stage scroller">
        {renderError ? (
          <div className="empty-preview error-text">{renderError}</div>
        ) : !hasPdf ? (
          <div className="empty-preview">
            {isCompiling
              ? "Compiling with Tectonic..."
              : "Press Compile (Ctrl+B) to render your LaTeX document."}
          </div>
        ) : (
          pages.map((meta) => {
            const pageW = Math.floor(meta.widthPt * zoom);
            const pageH = Math.floor(meta.heightPt * zoom);
            const showHighlight =
              highlightBox && highlightBox.page === meta.pageNumber;

            return (
              <div
                key={meta.pageNumber}
                data-page-number={meta.pageNumber}
                ref={(el) => {
                  if (el) pageWrapRefs.current.set(meta.pageNumber, el);
                  else pageWrapRefs.current.delete(meta.pageNumber);
                }}
                className={`pdf-page-sheet ${meta.pageNumber > 1 ? "pdf-page-deferred" : ""}`}
                style={{
                  width: `${pageW}px`,
                  height: `${pageH}px`,
                }}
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
                  style={{ width: `${pageW}px`, height: `${pageH}px` }}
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
