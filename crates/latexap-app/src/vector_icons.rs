//! Crisp antialiased SF-Symbol-inspired vector icon painter for the LaTeXaP Ribbon & Chrome.
//!
//! Renders geometric strokes and shapes directly via `egui::Painter` at arbitrary Retina DPI
//! so every ribbon tab and 58x48 Office ribbon button has razor-sharp macOS iconography
//! without blurry or missing Unicode emojis.

use egui::{pos2, vec2, Align2, Color32, CornerRadius, FontId, Painter, Pos2, Rect, Shape, Stroke, StrokeKind};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RibbonIcon {
    // Ribbon Tabs (12pt)
    TabHome,
    TabInsert,
    TabDesign,
    TabReviewShield,
    TabViewPanels,

    // File Group
    DocPlus,
    DocOnDoc,
    Folder,
    FolderPlus,
    SaveDown,
    ExportUpDoc,

    // Typeset Group
    PlayFill,
    Bolt,
    BoltSlash,
    Gauge,
    SyncLR,
    Scope,

    // Quick Insert / Insert Tab
    QuoteBubble,
    PhotoPlus,
    FunctionFx,
    Matrix3x3,
    TableCells,
    ChartLine,
    TrayDown,
    WandStars,
    CurlyBraces,
    PackageCube,
    SnippetsSquare,

    // Editing & Proofing
    Magnifier,
    MagnifierPlus,
    MagnifierMinus,
    MagnifierFit,
    ReplaceCycle,
    Percent,
    TextWrap,
    SpellAbc,
    Globe,
    CheckSeal,
    Checklist,
    WarningTriangle,
    BarChartDoc,
    GradCap,

    // Design & Typography
    TypographyAa,
    FontSize,
    FontSmaller,
    FontLarger,
    BookClosed,
    BooksVertical,
    ItalicI,
    Sun,
    Moon,

    // GitHub & Panels
    CloudDrive,
    GitBranch,
    SyncArrowsCircle,
    ClockHistory,
    DocRichText,
    SidebarLeft,
    SidebarRight,
    ConsoleBottom,
    OutlineList,
    CodeSlash,
    EngineCpu,
}

/// Paints a crisp centered vector icon inside `rect` using `color`.
pub fn paint_icon(painter: &Painter, rect: Rect, icon: RibbonIcon, color: Color32) {
    let c = rect.center();
    let s = rect.height().min(rect.width());
    let r = s * 0.44;
    let sw = (s * 0.085).clamp(1.35, 1.85);
    let stroke = Stroke::new(sw, color);

    match icon {
        RibbonIcon::TabHome => {
            // Roof + house walls
            painter.line_segment([pos2(c.x - r, c.y + 0.5), pos2(c.x, c.y - r * 0.88)], stroke);
            painter.line_segment([pos2(c.x, c.y - r * 0.88), pos2(c.x + r, c.y + 0.5)], stroke);
            let body = Rect::from_min_max(pos2(c.x - r * 0.68, c.y - 0.5), pos2(c.x + r * 0.68, c.y + r * 0.88));
            painter.line_segment([body.left_top(), body.left_bottom()], stroke);
            painter.line_segment([body.left_bottom(), body.right_bottom()], stroke);
            painter.line_segment([body.right_bottom(), body.right_top()], stroke);
        }
        RibbonIcon::TabInsert => {
            let b = Rect::from_center_size(c, vec2(r * 1.65, r * 1.65));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            painter.line_segment([pos2(c.x - r * 0.42, c.y), pos2(c.x + r * 0.42, c.y)], stroke);
            painter.line_segment([pos2(c.x, c.y - r * 0.42), pos2(c.x, c.y + r * 0.42)], stroke);
        }
        RibbonIcon::TabDesign => {
            // Artist palette / brush nib
            painter.circle_stroke(c, r * 0.84, stroke);
            painter.circle_filled(pos2(c.x - r * 0.30, c.y - r * 0.22), sw * 0.85, color);
            painter.circle_filled(pos2(c.x + r * 0.22, c.y - r * 0.32), sw * 0.85, color);
            painter.circle_filled(pos2(c.x + r * 0.34, c.y + r * 0.18), sw * 0.85, color);
        }
        RibbonIcon::TabReviewShield => {
            // Shield outline + check
            let top = pos2(c.x, c.y - r * 0.90);
            let lt = pos2(c.x - r * 0.76, c.y - r * 0.52);
            let rt = pos2(c.x + r * 0.76, c.y - r * 0.52);
            let lb = pos2(c.x - r * 0.58, c.y + r * 0.32);
            let rb = pos2(c.x + r * 0.58, c.y + r * 0.32);
            let bot = pos2(c.x, c.y + r * 0.94);
            for (a, b) in [(top, lt), (lt, lb), (lb, bot), (bot, rb), (rb, rt), (rt, top)] {
                painter.line_segment([a, b], stroke);
            }
            paint_checkmark(painter, c, r * 0.38, stroke);
        }
        RibbonIcon::TabViewPanels | RibbonIcon::SidebarLeft => {
            let b = Rect::from_center_size(c, vec2(r * 1.88, r * 1.44));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            let split_x = b.min.x + b.width() * 0.33;
            painter.line_segment([pos2(split_x, b.min.y + 1.0), pos2(split_x, b.max.y - 1.0)], stroke);
            let fill_r = Rect::from_min_max(b.min + vec2(1.5, 1.5), pos2(split_x, b.max.y - 1.5));
            painter.rect_filled(fill_r, CornerRadius::same(2), color.gamma_multiply(0.28));
        }
        RibbonIcon::SidebarRight => {
            let b = Rect::from_center_size(c, vec2(r * 1.88, r * 1.44));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            let split_x = b.min.x + b.width() * 0.67;
            painter.line_segment([pos2(split_x, b.min.y + 1.0), pos2(split_x, b.max.y - 1.0)], stroke);
            let fill_r = Rect::from_min_max(pos2(split_x, b.min.y + 1.5), b.max - vec2(1.5, 1.5));
            painter.rect_filled(fill_r, CornerRadius::same(2), color.gamma_multiply(0.28));
        }
        RibbonIcon::ConsoleBottom => {
            let b = Rect::from_center_size(c, vec2(r * 1.88, r * 1.44));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            let split_y = b.min.y + b.height() * 0.62;
            painter.line_segment([pos2(b.min.x + 1.0, split_y), pos2(b.max.x - 1.0, split_y)], stroke);
            let fill_r = Rect::from_min_max(pos2(b.min.x + 1.5, split_y), b.max - vec2(1.5, 1.5));
            painter.rect_filled(fill_r, CornerRadius::same(2), color.gamma_multiply(0.28));
        }
        RibbonIcon::DocPlus => {
            paint_doc_outline(painter, pos2(c.x - r * 0.14, c.y), r * 0.90, stroke);
            let bc = pos2(c.x + r * 0.56, c.y + r * 0.46);
            painter.line_segment([pos2(bc.x - r * 0.28, bc.y), pos2(bc.x + r * 0.28, bc.y)], stroke);
            painter.line_segment([pos2(bc.x, bc.y - r * 0.28), pos2(bc.x, bc.y + r * 0.28)], stroke);
        }
        RibbonIcon::DocOnDoc => {
            // Back page corner + front document outline (`doc.on.doc` for Templates)
            let back_l = c.x - r * 0.80;
            let back_t = c.y - r * 0.90;
            let back_r = c.x + r * 0.34;
            let back_b = c.y + r * 0.56;
            painter.line_segment([pos2(back_l, back_t), pos2(back_r, back_t)], stroke);
            painter.line_segment([pos2(back_l, back_t), pos2(back_l, back_b)], stroke);
            paint_doc_outline(painter, pos2(c.x + r * 0.16, c.y + r * 0.12), r * 0.82, stroke);
        }
        RibbonIcon::DocRichText => {
            paint_doc_outline(painter, c, r * 0.92, stroke);
            for dy in [-0.15, 0.18, 0.50] {
                painter.line_segment(
                    [pos2(c.x - r * 0.36, c.y + r * dy), pos2(c.x + r * 0.36, c.y + r * dy)],
                    Stroke::new(sw * 0.85, color),
                );
            }
        }
        RibbonIcon::Folder | RibbonIcon::FolderPlus => {
            let b = Rect::from_min_max(pos2(c.x - r * 0.95, c.y - r * 0.46), pos2(c.x + r * 0.95, c.y + r * 0.78));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            // Folder top tab
            let tab = [
                pos2(b.min.x + 1.0, b.min.y),
                pos2(b.min.x + 1.0, b.min.y - r * 0.30),
                pos2(c.x - r * 0.12, b.min.y - r * 0.30),
                pos2(c.x + r * 0.10, b.min.y),
            ];
            for w in tab.windows(2) {
                painter.line_segment([w[0], w[1]], stroke);
            }
            if icon == RibbonIcon::FolderPlus {
                let pc = b.center();
                painter.line_segment([pos2(pc.x - r * 0.26, pc.y), pos2(pc.x + r * 0.26, pc.y)], stroke);
                painter.line_segment([pos2(pc.x, pc.y - r * 0.26), pos2(pc.x, pc.y + r * 0.26)], stroke);
            }
        }
        RibbonIcon::SaveDown | RibbonIcon::TrayDown => {
            // Tray U-shape + downward arrow
            let l = c.x - r * 0.82;
            let rr = c.x + r * 0.82;
            let bot = c.y + r * 0.82;
            let mid = c.y + r * 0.18;
            painter.line_segment([pos2(l, mid), pos2(l, bot)], stroke);
            painter.line_segment([pos2(l, bot), pos2(rr, bot)], stroke);
            painter.line_segment([pos2(rr, bot), pos2(rr, mid)], stroke);
            let tip = pos2(c.x, c.y + r * 0.36);
            painter.line_segment([pos2(c.x, c.y - r * 0.85), tip], stroke);
            painter.line_segment([pos2(c.x - r * 0.38, c.y - r * 0.04), tip], stroke);
            painter.line_segment([pos2(c.x + r * 0.38, c.y - r * 0.04), tip], stroke);
        }
        RibbonIcon::ExportUpDoc => {
            paint_doc_outline(painter, pos2(c.x - r * 0.10, c.y + r * 0.08), r * 0.86, stroke);
            let tip = pos2(c.x + r * 0.45, c.y - r * 0.78);
            painter.line_segment([pos2(c.x + r * 0.45, c.y + r * 0.25), tip], stroke);
            painter.line_segment([pos2(tip.x - r * 0.28, tip.y + r * 0.30), tip], stroke);
            painter.line_segment([pos2(tip.x + r * 0.28, tip.y + r * 0.30), tip], stroke);
        }
        RibbonIcon::PlayFill => {
            let pts = vec![
                pos2(c.x - r * 0.56, c.y - r * 0.78),
                pos2(c.x + r * 0.78, c.y),
                pos2(c.x - r * 0.56, c.y + r * 0.78),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        RibbonIcon::Bolt | RibbonIcon::BoltSlash => {
            let pts = vec![
                pos2(c.x + r * 0.16, c.y - r * 0.94),
                pos2(c.x - r * 0.58, c.y + r * 0.08),
                pos2(c.x - r * 0.02, c.y + r * 0.08),
                pos2(c.x - r * 0.18, c.y + r * 0.94),
                pos2(c.x + r * 0.58, c.y - r * 0.08),
                pos2(c.x + r * 0.02, c.y - r * 0.08),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
            if icon == RibbonIcon::BoltSlash {
                painter.line_segment([pos2(c.x - r * 0.85, c.y - r * 0.75), pos2(c.x + r * 0.85, c.y + r * 0.75)], stroke);
            }
        }
        RibbonIcon::Gauge => {
            // Semicircle dial + needle
            let segs = 12;
            let mut prev = None;
            for i in 0..=segs {
                let a = std::f32::consts::PI * (1.0 + (i as f32 / segs as f32));
                let p = pos2(c.x + a.cos() * r * 0.88, c.y + r * 0.34 + a.sin() * r * 0.88);
                if let Some(pr) = prev {
                    painter.line_segment([pr, p], stroke);
                }
                prev = Some(p);
            }
            let hub = pos2(c.x, c.y + r * 0.34);
            painter.circle_filled(hub, sw * 1.1, color);
            painter.line_segment([hub, pos2(c.x + r * 0.50, c.y - r * 0.24)], stroke);
        }
        RibbonIcon::SyncLR => {
            let b = Rect::from_center_size(c, vec2(r * 1.80, r * 1.56));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            let y1 = c.y - r * 0.28;
            let y2 = c.y + r * 0.28;
            painter.line_segment([pos2(c.x - r * 0.48, y1), pos2(c.x + r * 0.48, y1)], stroke);
            painter.line_segment([pos2(c.x + r * 0.22, y1 - r * 0.22), pos2(c.x + r * 0.48, y1)], stroke);
            painter.line_segment([pos2(c.x + r * 0.22, y1 + r * 0.22), pos2(c.x + r * 0.48, y1)], stroke);

            painter.line_segment([pos2(c.x + r * 0.48, y2), pos2(c.x - r * 0.48, y2)], stroke);
            painter.line_segment([pos2(c.x - r * 0.22, y2 - r * 0.22), pos2(c.x - r * 0.48, y2)], stroke);
            painter.line_segment([pos2(c.x - r * 0.22, y2 + r * 0.22), pos2(c.x - r * 0.48, y2)], stroke);
        }
        RibbonIcon::Scope => {
            painter.circle_stroke(c, r * 0.72, stroke);
            painter.circle_filled(c, sw * 0.9, color);
            painter.line_segment([pos2(c.x - r, c.y), pos2(c.x - r * 0.42, c.y)], stroke);
            painter.line_segment([pos2(c.x + r * 0.42, c.y), pos2(c.x + r, c.y)], stroke);
            painter.line_segment([pos2(c.x, c.y - r), pos2(c.x, c.y - r * 0.42)], stroke);
            painter.line_segment([pos2(c.x, c.y + r * 0.42), pos2(c.x, c.y + r)], stroke);
        }
        RibbonIcon::QuoteBubble => {
            let b = Rect::from_min_max(pos2(c.x - r * 0.92, c.y - r * 0.78), pos2(c.x + r * 0.92, c.y + r * 0.56));
            painter.rect_stroke(b, CornerRadius::same(5), stroke, StrokeKind::Inside);
            painter.text(b.center(), Align2::CENTER_CENTER, "“”", FontId::proportional(s * 0.62), color);
        }
        RibbonIcon::PhotoPlus => {
            let b = Rect::from_center_size(c, vec2(r * 1.84, r * 1.46));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            painter.circle_filled(pos2(b.min.x + b.width() * 0.28, b.min.y + b.height() * 0.32), sw * 1.1, color);
            // Mountain peaks
            let p1 = pos2(b.min.x + 2.0, b.max.y - 2.0);
            let p2 = pos2(c.x - r * 0.14, c.y + r * 0.04);
            let p3 = pos2(c.x + r * 0.20, c.y + r * 0.36);
            let p4 = pos2(c.x + r * 0.48, c.y - r * 0.08);
            let p5 = pos2(b.max.x - 2.0, b.max.y - 2.0);
            for (a, d) in [(p1, p2), (p2, p3), (p3, p4), (p4, p5)] {
                painter.line_segment([a, d], stroke);
            }
        }
        RibbonIcon::FunctionFx => {
            painter.text(c, Align2::CENTER_CENTER, "ƒ(x)", FontId::proportional(s * 0.64), color);
        }
        RibbonIcon::Matrix3x3 => {
            // Matrix brackets [ ... ] + 3x3 dots
            let l = c.x - r * 0.82;
            let rr = c.x + r * 0.82;
            let t = c.y - r * 0.82;
            let b = c.y + r * 0.82;
            painter.line_segment([pos2(l + 3.0, t), pos2(l, t)], stroke);
            painter.line_segment([pos2(l, t), pos2(l, b)], stroke);
            painter.line_segment([pos2(l, b), pos2(l + 3.0, b)], stroke);
            painter.line_segment([pos2(rr - 3.0, t), pos2(rr, t)], stroke);
            painter.line_segment([pos2(rr, t), pos2(rr, b)], stroke);
            painter.line_segment([pos2(rr, b), pos2(rr - 3.0, b)], stroke);
            for dx in [-0.38, 0.0, 0.38] {
                for dy in [-0.38, 0.0, 0.38] {
                    painter.circle_filled(pos2(c.x + r * dx, c.y + r * dy), sw * 0.72, color);
                }
            }
        }
        RibbonIcon::TableCells => {
            let b = Rect::from_center_size(c, vec2(r * 1.84, r * 1.52));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            let hy = b.min.y + b.height() * 0.34;
            let my = b.min.y + b.height() * 0.67;
            painter.line_segment([pos2(b.min.x, hy), pos2(b.max.x, hy)], stroke);
            painter.line_segment([pos2(b.min.x, my), pos2(b.max.x, my)], Stroke::new(sw * 0.8, color));
            let cx1 = b.min.x + b.width() * 0.34;
            let cx2 = b.min.x + b.width() * 0.67;
            painter.line_segment([pos2(cx1, hy), pos2(cx1, b.max.y)], Stroke::new(sw * 0.8, color));
            painter.line_segment([pos2(cx2, hy), pos2(cx2, b.max.y)], Stroke::new(sw * 0.8, color));
        }
        RibbonIcon::ChartLine => {
            let o = pos2(c.x - r * 0.82, c.y + r * 0.76);
            painter.line_segment([pos2(o.x, c.y - r * 0.80), o], stroke);
            painter.line_segment([o, pos2(c.x + r * 0.88, o.y)], stroke);
            let pts = [
                pos2(c.x - r * 0.56, c.y + r * 0.42),
                pos2(c.x - r * 0.12, c.y - r * 0.04),
                pos2(c.x + r * 0.26, c.y + r * 0.18),
                pos2(c.x + r * 0.74, c.y - r * 0.58),
            ];
            for w in pts.windows(2) {
                painter.line_segment([w[0], w[1]], stroke);
            }
            for &p in &pts {
                painter.circle_filled(p, sw * 0.9, color);
            }
        }
        RibbonIcon::WandStars => {
            painter.line_segment([pos2(c.x - r * 0.82, c.y + r * 0.82), pos2(c.x + r * 0.42, c.y - r * 0.42)], stroke);
            paint_sparkle(painter, pos2(c.x + r * 0.56, c.y - r * 0.56), r * 0.34, stroke);
            paint_sparkle(painter, pos2(c.x - r * 0.22, c.y - r * 0.58), r * 0.22, stroke);
            paint_sparkle(painter, pos2(c.x + r * 0.62, c.y + r * 0.16), r * 0.22, stroke);
        }
        RibbonIcon::CurlyBraces => {
            painter.text(c, Align2::CENTER_CENTER, "{ }", FontId::monospace(s * 0.66), color);
        }
        RibbonIcon::SnippetsSquare => {
            let b = Rect::from_center_size(c, vec2(r * 1.76, r * 1.56));
            painter.rect_stroke(b, CornerRadius::same(3), stroke, StrokeKind::Inside);
            painter.text(c, Align2::CENTER_CENTER, "{}", FontId::monospace(s * 0.48), color);
        }
        RibbonIcon::PackageCube => {
            // Isometric 3D shipping box
            let top = pos2(c.x, c.y - r * 0.92);
            let l = pos2(c.x - r * 0.82, c.y - r * 0.44);
            let rr = pos2(c.x + r * 0.82, c.y - r * 0.44);
            let mid = pos2(c.x, c.y + r * 0.04);
            let lb = pos2(c.x - r * 0.82, c.y + r * 0.48);
            let rb = pos2(c.x + r * 0.82, c.y + r * 0.48);
            let bot = pos2(c.x, c.y + r * 0.94);
            for (a, b) in [
                (top, l),
                (top, rr),
                (l, mid),
                (rr, mid),
                (l, lb),
                (rr, rb),
                (lb, bot),
                (rb, bot),
                (mid, bot),
            ] {
                painter.line_segment([a, b], stroke);
            }
        }
        RibbonIcon::Magnifier
        | RibbonIcon::MagnifierPlus
        | RibbonIcon::MagnifierMinus
        | RibbonIcon::MagnifierFit => {
            let gc = pos2(c.x - r * 0.16, c.y - r * 0.16);
            let gr = r * 0.62;
            painter.circle_stroke(gc, gr, stroke);
            painter.line_segment(
                [pos2(gc.x + gr * 0.70, gc.y + gr * 0.70), pos2(c.x + r * 0.85, c.y + r * 0.85)],
                Stroke::new(sw * 1.25, color),
            );
            if matches!(icon, RibbonIcon::MagnifierPlus | RibbonIcon::MagnifierMinus) {
                painter.line_segment([pos2(gc.x - gr * 0.42, gc.y), pos2(gc.x + gr * 0.42, gc.y)], stroke);
            }
            if icon == RibbonIcon::MagnifierPlus {
                painter.line_segment([pos2(gc.x, gc.y - gr * 0.42), pos2(gc.x, gc.y + gr * 0.42)], stroke);
            }
            if icon == RibbonIcon::MagnifierFit {
                painter.circle_filled(gc, sw * 0.95, color);
            }
        }
        RibbonIcon::ReplaceCycle | RibbonIcon::SyncArrowsCircle => {
            let ar = r * 0.74;
            draw_arc(painter, c, ar, -2.5, -0.4, stroke);
            draw_arc(painter, c, ar, 0.64, 2.74, stroke);
            let tip1 = pos2(c.x + (-0.4f32).cos() * ar, c.y + (-0.4f32).sin() * ar);
            painter.line_segment([pos2(tip1.x - r * 0.30, tip1.y - r * 0.10), tip1], stroke);
            painter.line_segment([pos2(tip1.x - r * 0.04, tip1.y - r * 0.34), tip1], stroke);

            let tip2 = pos2(c.x + (2.74f32).cos() * ar, c.y + (2.74f32).sin() * ar);
            painter.line_segment([pos2(tip2.x + r * 0.30, tip2.y + r * 0.10), tip2], stroke);
            painter.line_segment([pos2(tip2.x + r * 0.04, tip2.y + r * 0.34), tip2], stroke);
        }
        RibbonIcon::Percent => {
            painter.line_segment([pos2(c.x + r * 0.65, c.y - r * 0.68), pos2(c.x - r * 0.65, c.y + r * 0.68)], stroke);
            painter.circle_stroke(pos2(c.x - r * 0.44, c.y - r * 0.44), r * 0.25, stroke);
            painter.circle_stroke(pos2(c.x + r * 0.44, c.y + r * 0.44), r * 0.25, stroke);
        }
        RibbonIcon::TextWrap => {
            // Top full line, middle line wrapping around with U-turn return arrow, short bottom line
            let top_y = c.y - r * 0.58;
            let mid_y = c.y - r * 0.04;
            let bot_y = c.y + r * 0.54;
            painter.line_segment([pos2(c.x - r * 0.84, top_y), pos2(c.x + r * 0.84, top_y)], stroke);
            painter.line_segment([pos2(c.x - r * 0.84, mid_y), pos2(c.x + r * 0.44, mid_y)], stroke);
            draw_arc(
                painter,
                pos2(c.x + r * 0.44, (mid_y + bot_y) * 0.5),
                (bot_y - mid_y) * 0.5,
                -std::f32::consts::FRAC_PI_2,
                std::f32::consts::FRAC_PI_2,
                stroke,
            );
            let arrow_tip = pos2(c.x + r * 0.04, bot_y);
            painter.line_segment([pos2(c.x + r * 0.44, bot_y), arrow_tip], stroke);
            painter.line_segment([pos2(arrow_tip.x + r * 0.24, arrow_tip.y - r * 0.22), arrow_tip], stroke);
            painter.line_segment([pos2(arrow_tip.x + r * 0.24, arrow_tip.y + r * 0.22), arrow_tip], stroke);
            painter.line_segment([pos2(c.x - r * 0.84, bot_y), pos2(c.x - r * 0.28, bot_y)], stroke);
        }
        RibbonIcon::SpellAbc => {
            painter.text(pos2(c.x, c.y - r * 0.16), Align2::CENTER_CENTER, "Abc", FontId::proportional(s * 0.52), color);
            paint_checkmark(painter, pos2(c.x + r * 0.32, c.y + r * 0.54), r * 0.34, stroke);
            painter.line_segment(
                [pos2(c.x - r * 0.72, c.y + r * 0.58), pos2(c.x + r * 0.02, c.y + r * 0.58)],
                 stroke,
            );
        }
        RibbonIcon::TypographyAa | RibbonIcon::FontSize => {
            painter.text(c, Align2::CENTER_CENTER, "Aa", FontId::proportional(s * 0.64), color);
        }
        RibbonIcon::FontSmaller => {
            painter.text(pos2(c.x - r * 0.18, c.y + 0.5), Align2::CENTER_CENTER, "A", FontId::proportional(s * 0.58), color);
            painter.line_segment([pos2(c.x + r * 0.30, c.y - r * 0.25), pos2(c.x + r * 0.78, c.y - r * 0.25)], stroke);
        }
        RibbonIcon::FontLarger => {
            painter.text(pos2(c.x - r * 0.20, c.y + 0.5), Align2::CENTER_CENTER, "A", FontId::proportional(s * 0.66), color);
            let pc = pos2(c.x + r * 0.54, c.y - r * 0.28);
            painter.line_segment([pos2(pc.x - r * 0.24, pc.y), pos2(pc.x + r * 0.24, pc.y)], stroke);
            painter.line_segment([pos2(pc.x, pc.y - r * 0.24), pos2(pc.x, pc.y + r * 0.24)], stroke);
        }
        RibbonIcon::BookClosed => {
            let b = Rect::from_center_size(c, vec2(r * 1.42, r * 1.72));
            painter.rect_stroke(b, CornerRadius::same(2), stroke, StrokeKind::Inside);
            let spine = b.min.x + b.width() * 0.24;
            painter.line_segment([pos2(spine, b.min.y), pos2(spine, b.max.y)], stroke);
        }
        RibbonIcon::BooksVertical => {
            let b1 = Rect::from_min_max(pos2(c.x - r * 0.84, c.y - r * 0.76), pos2(c.x - r * 0.38, c.y + r * 0.80));
            let b2 = Rect::from_min_max(pos2(c.x - r * 0.28, c.y - r * 0.84), pos2(c.x + r * 0.18, c.y + r * 0.80));
            painter.rect_stroke(b1, CornerRadius::same(1), stroke, StrokeKind::Inside);
            painter.rect_stroke(b2, CornerRadius::same(1), stroke, StrokeKind::Inside);
            // Tilted 3rd book
            let p1 = pos2(c.x + r * 0.26, c.y - r * 0.72);
            let p2 = pos2(c.x + r * 0.68, c.y - r * 0.82);
            let p3 = pos2(c.x + r * 0.92, c.y + r * 0.74);
            let p4 = pos2(c.x + r * 0.50, c.y + r * 0.82);
            for (a, d) in [(p1, p2), (p2, p3), (p3, p4), (p4, p1)] {
                painter.line_segment([a, d], stroke);
            }
        }
        RibbonIcon::ItalicI => {
            painter.line_segment([pos2(c.x - r * 0.10, c.y - r * 0.72), pos2(c.x + r * 0.54, c.y - r * 0.72)], stroke);
            painter.line_segment([pos2(c.x + r * 0.22, c.y - r * 0.72), pos2(c.x - r * 0.22, c.y + r * 0.72)], stroke);
            painter.line_segment([pos2(c.x - r * 0.54, c.y + r * 0.72), pos2(c.x + r * 0.10, c.y + r * 0.72)], stroke);
        }
        RibbonIcon::Sun => {
            painter.circle_stroke(c, r * 0.44, stroke);
            for i in 0..8 {
                let a = (i as f32) * std::f32::consts::FRAC_PI_4;
                painter.line_segment(
                    [
                        pos2(c.x + a.cos() * r * 0.64, c.y + a.sin() * r * 0.64),
                        pos2(c.x + a.cos() * r * 0.94, c.y + a.sin() * r * 0.94),
                    ],
                    stroke,
                );
            }
        }
        RibbonIcon::Moon => {
            draw_arc(painter, c, r * 0.76, 0.55, 4.35, Stroke::new(sw * 1.15, color));
            draw_arc(
                painter,
                pos2(c.x + r * 0.34, c.y - r * 0.26),
                r * 0.62,
                1.05,
                3.85,
                Stroke::new(sw * 0.95, color),
            );
        }
        RibbonIcon::Globe => {
            let gr = r * 0.82;
            painter.circle_stroke(c, gr, stroke);
            painter.line_segment([pos2(c.x - gr, c.y), pos2(c.x + gr, c.y)], Stroke::new(sw * 0.85, color));
            painter.line_segment([pos2(c.x, c.y - gr), pos2(c.x, c.y + gr)], Stroke::new(sw * 0.85, color));
            draw_arc(painter, pos2(c.x - gr * 0.55, c.y), gr * 0.95, -0.92, 0.92, Stroke::new(sw * 0.8, color));
            draw_arc(painter, pos2(c.x + gr * 0.55, c.y), gr * 0.95, 2.22, 4.06, Stroke::new(sw * 0.8, color));
        }
        RibbonIcon::CheckSeal => {
            painter.circle_stroke(c, r * 0.80, stroke);
            paint_checkmark(painter, c, r * 0.42, stroke);
        }
        RibbonIcon::Checklist => {
            for (idx, dy) in [-0.46f32, 0.04, 0.54].into_iter().enumerate() {
                let y = c.y + r * dy;
                if idx < 2 {
                    paint_checkmark(painter, pos2(c.x - r * 0.58, y), r * 0.22, stroke);
                } else {
                    painter.circle_filled(pos2(c.x - r * 0.58, y), sw * 0.8, color);
                }
                painter.line_segment([pos2(c.x - r * 0.16, y), pos2(c.x + r * 0.82, y)], stroke);
            }
        }
        RibbonIcon::WarningTriangle => {
            let top = pos2(c.x, c.y - r * 0.84);
            let lb = pos2(c.x - r * 0.90, c.y + r * 0.78);
            let rb = pos2(c.x + r * 0.90, c.y + r * 0.78);
            painter.line_segment([top, lb], stroke);
            painter.line_segment([lb, rb], stroke);
            painter.line_segment([rb, top], stroke);
            painter.line_segment([pos2(c.x, c.y - r * 0.26), pos2(c.x, c.y + r * 0.28)], stroke);
            painter.circle_filled(pos2(c.x, c.y + r * 0.54), sw * 0.85, color);
        }
        RibbonIcon::BarChartDoc => {
            paint_doc_outline(painter, c, r * 0.92, stroke);
            painter.line_segment([pos2(c.x - r * 0.36, c.y - r * 0.12), pos2(c.x + r * 0.12, c.y - r * 0.12)], stroke);
            painter.line_segment([pos2(c.x - r * 0.36, c.y + r * 0.20), pos2(c.x + r * 0.36, c.y + r * 0.20)], stroke);
            painter.line_segment([pos2(c.x - r * 0.36, c.y + r * 0.52), pos2(c.x - r * 0.02, c.y + r * 0.52)], stroke);
        }
        RibbonIcon::GradCap => {
            let top = pos2(c.x, c.y - r * 0.66);
            let l = pos2(c.x - r * 0.96, c.y - r * 0.14);
            let rr = pos2(c.x + r * 0.96, c.y - r * 0.14);
            let bot = pos2(c.x, c.y + r * 0.36);
            for (a, b) in [(top, l), (l, bot), (bot, rr), (rr, top)] {
                painter.line_segment([a, b], stroke);
            }
            // Skullcap + tassel
            painter.line_segment([pos2(c.x - r * 0.52, c.y + r * 0.12), pos2(c.x - r * 0.52, c.y + r * 0.62)], stroke);
            painter.line_segment([pos2(c.x - r * 0.52, c.y + r * 0.62), pos2(c.x + r * 0.52, c.y + r * 0.62)], stroke);
            painter.line_segment([pos2(c.x + r * 0.52, c.y + r * 0.62), pos2(c.x + r * 0.52, c.y + r * 0.12)], stroke);
            painter.line_segment([rr, pos2(rr.x, c.y + r * 0.56)], stroke);
        }
        RibbonIcon::CloudDrive => {
            draw_arc(painter, pos2(c.x - r * 0.38, c.y + r * 0.16), r * 0.44, 1.57, 4.71, stroke);
            draw_arc(painter, pos2(c.x + r * 0.04, c.y - r * 0.14), r * 0.54, 3.35, 6.15, stroke);
            draw_arc(painter, pos2(c.x + r * 0.48, c.y + r * 0.20), r * 0.40, -1.35, 1.57, stroke);
            painter.line_segment(
                [pos2(c.x - r * 0.38, c.y + r * 0.60), pos2(c.x + r * 0.48, c.y + r * 0.60)],
                stroke,
            );
        }
        RibbonIcon::GitBranch => {
            let n1 = pos2(c.x - r * 0.42, c.y - r * 0.62);
            let n2 = pos2(c.x - r * 0.42, c.y + r * 0.62);
            let n3 = pos2(c.x + r * 0.48, c.y - r * 0.24);
            painter.circle_stroke(n1, r * 0.24, stroke);
            painter.circle_stroke(n2, r * 0.24, stroke);
            painter.circle_stroke(n3, r * 0.24, stroke);
            painter.line_segment([pos2(n1.x, n1.y + r * 0.24), pos2(n2.x, n2.y - r * 0.24)], stroke);
            painter.line_segment([pos2(n1.x, c.y + r * 0.16), pos2(n3.x, n3.y + r * 0.24)], stroke);
        }
        RibbonIcon::ClockHistory => {
            let cr = r * 0.78;
            draw_arc(painter, c, cr, -2.35, 3.45, stroke);
            let tip = pos2(c.x + (-2.35f32).cos() * cr, c.y + (-2.35f32).sin() * cr);
            painter.line_segment([pos2(tip.x, tip.y + r * 0.34), tip], stroke);
            painter.line_segment([pos2(tip.x + r * 0.34, tip.y), tip], stroke);
            painter.line_segment([c, pos2(c.x, c.y - r * 0.44)], stroke);
            painter.line_segment([c, pos2(c.x + r * 0.34, c.y + r * 0.14)], stroke);
        }
        RibbonIcon::OutlineList => {
            for (indent, dy) in [(0.0f32, -0.52f32), (0.34, 0.0), (0.34, 0.52)] {
                let y = c.y + r * dy;
                let x0 = c.x - r * 0.84 + r * indent;
                painter.circle_filled(pos2(x0, y), sw * 0.85, color);
                painter.line_segment([pos2(x0 + r * 0.30, y), pos2(c.x + r * 0.84, y)], stroke);
            }
        }
        RibbonIcon::CodeSlash => {
            // < / >
            painter.line_segment([pos2(c.x - r * 0.46, c.y - r * 0.44), pos2(c.x - r * 0.88, c.y)], stroke);
            painter.line_segment([pos2(c.x - r * 0.88, c.y), pos2(c.x - r * 0.46, c.y + r * 0.44)], stroke);

            painter.line_segment([pos2(c.x + r * 0.46, c.y - r * 0.44), pos2(c.x + r * 0.88, c.y)], stroke);
            painter.line_segment([pos2(c.x + r * 0.88, c.y), pos2(c.x + r * 0.46, c.y + r * 0.44)], stroke);

            painter.line_segment([pos2(c.x + r * 0.18, c.y - r * 0.62), pos2(c.x - r * 0.18, c.y + r * 0.62)], stroke);
        }
        RibbonIcon::EngineCpu => {
            let b = Rect::from_center_size(c, vec2(r * 1.24, r * 1.24));
            painter.rect_stroke(b, CornerRadius::same(2), stroke, StrokeKind::Inside);
            for d in [-0.32f32, 0.32] {
                painter.line_segment([pos2(c.x + r * d, b.min.y - r * 0.32), pos2(c.x + r * d, b.min.y)], stroke);
                painter.line_segment([pos2(c.x + r * d, b.max.y), pos2(c.x + r * d, b.max.y + r * 0.32)], stroke);
                painter.line_segment([pos2(b.min.x - r * 0.32, c.y + r * d), pos2(b.min.x, c.y + r * d)], stroke);
                painter.line_segment([pos2(b.max.x, c.y + r * d), pos2(b.max.x + r * 0.32, c.y + r * d)], stroke);
            }
        }
    }
}

/// Paints a crisp vector downward or upward chevron (`▾` / `▴`).
pub fn paint_chevron_down(painter: &Painter, center: Pos2, half_w: f32, color: Color32, up: bool) {
    let dy = half_w * 0.58;
    let stroke = Stroke::new(1.45, color);
    if up {
        let apex = pos2(center.x, center.y - dy * 0.5);
        painter.line_segment([pos2(center.x - half_w, center.y + dy * 0.5), apex], stroke);
        painter.line_segment([apex, pos2(center.x + half_w, center.y + dy * 0.5)], stroke);
    } else {
        let apex = pos2(center.x, center.y + dy * 0.5);
        painter.line_segment([pos2(center.x - half_w, center.y - dy * 0.5), apex], stroke);
        painter.line_segment([apex, pos2(center.x + half_w, center.y - dy * 0.5)], stroke);
    }
}

fn paint_doc_outline(painter: &Painter, c: Pos2, r: f32, stroke: Stroke) {
    let l = c.x - r * 0.68;
    let rr = c.x + r * 0.68;
    let t = c.y - r * 0.90;
    let b = c.y + r * 0.90;
    let fold = r * 0.42;
    let pts = [
        pos2(l, t),
        pos2(rr - fold, t),
        pos2(rr, t + fold),
        pos2(rr, b),
        pos2(l, b),
        pos2(l, t),
    ];
    for w in pts.windows(2) {
        painter.line_segment([w[0], w[1]], stroke);
    }
    painter.line_segment([pos2(rr - fold, t), pos2(rr - fold, t + fold)], stroke);
    painter.line_segment([pos2(rr - fold, t + fold), pos2(rr, t + fold)], stroke);
}

fn paint_checkmark(painter: &Painter, c: Pos2, r: f32, stroke: Stroke) {
    let p1 = pos2(c.x - r * 0.85, c.y + r * 0.05);
    let p2 = pos2(c.x - r * 0.22, c.y + r * 0.68);
    let p3 = pos2(c.x + r * 0.92, c.y - r * 0.62);
    painter.line_segment([p1, p2], stroke);
    painter.line_segment([p2, p3], stroke);
}

fn paint_sparkle(painter: &Painter, c: Pos2, r: f32, stroke: Stroke) {
    painter.line_segment([pos2(c.x - r, c.y), pos2(c.x + r, c.y)], stroke);
    painter.line_segment([pos2(c.x, c.y - r), pos2(c.x, c.y + r)], stroke);
}

fn draw_arc(painter: &Painter, c: Pos2, radius: f32, start_rad: f32, end_rad: f32, stroke: Stroke) {
    let steps = 12;
    let mut prev = None;
    for i in 0..=steps {
        let t = i as f32 / steps as f32;
        let a = start_rad + (end_rad - start_rad) * t;
        let p = pos2(c.x + a.cos() * radius, c.y + a.sin() * radius);
        if let Some(pr) = prev {
            painter.line_segment([pr, p], stroke);
        }
        prev = Some(p);
    }
}
