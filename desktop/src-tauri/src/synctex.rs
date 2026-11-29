use flate2::read::GzDecoder;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs::File;
use std::io::Read;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SyncTeXBox {
    pub page: usize,
    pub line: usize,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SyncTeXIndex {
    pub boxes: Vec<SyncTeXBox>,
}

/// Parses a gzipped `.synctex.gz` (or plain `.synctex`) file into a lightweight
/// coordinate index for bidirectional forward (editor -> PDF) and backward (PDF -> editor) sync.
/// All coordinates are stored in PDF points (1 pt = 1/72 in) with top-left origin,
/// matching SyncTeX's native top-down coordinate system (`v` grows downward).
pub fn parse_synctex_file(path: &Path) -> Result<SyncTeXIndex, String> {
    let mut file = File::open(path).map_err(|e| format!("Failed to open synctex file: {e}"))?;
    let mut raw_bytes = Vec::new();
    file.read_to_end(&mut raw_bytes)
        .map_err(|e| format!("Failed to read synctex file: {e}"))?;

    let content = if raw_bytes.len() >= 2 && raw_bytes[0] == 0x1f && raw_bytes[1] == 0x8b {
        let mut decoder = GzDecoder::new(&raw_bytes[..]);
        let mut text = String::new();
        decoder
            .read_to_string(&mut text)
            .map_err(|e| format!("Failed to decompress synctex.gz: {e}"))?;
        text
    } else {
        String::from_utf8_lossy(&raw_bytes).into_owned()
    };

    Ok(parse_synctex_text(&content))
}

pub fn parse_synctex_text(content: &str) -> SyncTeXIndex {
    let mut unit: f64 = 1.0;
    let mut magnification: f64 = 1000.0;
    let mut x_offset_sp: f64 = 0.0;
    let mut y_offset_sp: f64 = 0.0;

    let mut input_files: HashMap<usize, String> = HashMap::new();
    let mut main_tag: Option<usize> = None;
    let mut current_page: usize = 0;
    let mut boxes: Vec<SyncTeXBox> = Vec::new();

    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }
        if let Some(rest) = line.strip_prefix("Unit:") {
            if let Ok(v) = rest.trim().parse::<f64>() {
                unit = v;
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("Magnification:") {
            if let Ok(v) = rest.trim().parse::<f64>() {
                magnification = v;
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("X Offset:") {
            if let Ok(v) = rest.trim().parse::<f64>() {
                x_offset_sp = v;
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("Y Offset:") {
            if let Ok(v) = rest.trim().parse::<f64>() {
                y_offset_sp = v;
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("Input:") {
            if let Some((tag_str, path_str)) = rest.split_once(':') {
                if let Ok(tag) = tag_str.trim().parse::<usize>() {
                    let file_path = path_str.trim().to_string();
                    if main_tag.is_none()
                        && (file_path.ends_with("main.tex") || file_path.ends_with(".tex"))
                    {
                        main_tag = Some(tag);
                    }
                    input_files.insert(tag, file_path);
                }
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix('{') {
            if let Ok(page_num) = rest.trim().parse::<usize>() {
                current_page = page_num;
            }
            continue;
        }
        if line.starts_with('}') {
            continue;
        }

        // SyncTeX box records:
        // h<tag>,<line>:<h>,<v>:<W>,<H>,<D>
        // v<tag>,<line>:<h>,<v>:<W>,<H>,<D>
        // [<tag>,<line>:<h>,<v>:<W>,<H>,<D>
        // (<tag>,<line>:<h>,<v>:<W>,<H>,<D>
        // x<tag>,<line>:<h>,<v>
        let first = line.as_bytes()[0] as char;
        if !matches!(first, 'h' | 'v' | '[' | '(' | 'x' | 'k' | 'g') || current_page == 0 {
            continue;
        }

        let body = &line[1..];
        let mut parts = body.split(':');
        let Some(tag_line) = parts.next() else {
            continue;
        };
        let Some(coords) = parts.next() else {
            continue;
        };
        let dims = parts.next();

        let Some((tag_s, line_s)) = tag_line.split_once(',') else {
            continue;
        };
        let Ok(tag) = tag_s.parse::<usize>() else {
            continue;
        };
        if let Some(expected_tag) = main_tag {
            if tag != expected_tag {
                continue;
            }
        }
        // Line may include optional ",column"
        let line_only = line_s.split(',').next().unwrap_or(line_s);
        let Ok(src_line) = line_only.parse::<usize>() else {
            continue;
        };
        if src_line == 0 {
            continue;
        }

        let Some((h_s, v_s)) = coords.split_once(',') else {
            continue;
        };
        let (Ok(h_raw), Ok(v_raw)) = (h_s.parse::<f64>(), v_s.parse::<f64>()) else {
            continue;
        };

        // SyncTeX scaling factor to PDF points (72.27 pt/in vs 72 bp/in)
        let scale = unit * (magnification / 1000.0) / 65781.76;
        let x = (h_raw + x_offset_sp) * scale;
        let y = (v_raw + y_offset_sp) * scale;

        let (width, height) = if let Some(d_str) = dims {
            let mut d_parts = d_str.split(',');
            let w = d_parts
                .next()
                .and_then(|s| s.parse::<f64>().ok())
                .map(|v| (v * scale).abs())
                .unwrap_or(120.0);
            let h = d_parts
                .next()
                .and_then(|s| s.parse::<f64>().ok())
                .map(|v| (v * scale).abs())
                .unwrap_or(14.0);
            (w.max(24.0), h.max(12.0))
        } else {
            (120.0, 14.0)
        };

        boxes.push(SyncTeXBox {
            page: current_page,
            line: src_line,
            x,
            y: (y - height).max(0.0),
            width,
            height,
        });
    }

    let _ = input_files;
    SyncTeXIndex { boxes }
}

/// Forward Sync: find the best PDF box for a given 1-based editor line.
pub fn forward_lookup(index: &SyncTeXIndex, target_line: usize) -> Option<SyncTeXBox> {
    index
        .boxes
        .iter()
        .min_by_key(|b| b.line.abs_diff(target_line))
        .cloned()
}

/// Backward Sync: find the closest 1-based editor line for a click `(x, y)` in PDF points
/// (top-left origin) on `page`.
pub fn backward_lookup(index: &SyncTeXIndex, page: usize, x: f64, y: f64) -> Option<usize> {
    index
        .boxes
        .iter()
        .filter(|b| b.page == page)
        .min_by(|a, b| {
            let da = box_distance(a, x, y);
            let db = box_distance(b, x, y);
            da.total_cmp(&db)
        })
        .map(|b| b.line)
}

fn box_distance(b: &SyncTeXBox, x: f64, y: f64) -> f64 {
    let dx = if x < b.x {
        b.x - x
    } else if x > b.x + b.width {
        x - (b.x + b.width)
    } else {
        0.0
    };
    let dy = if y < b.y {
        b.y - y
    } else if y > b.y + b.height {
        y - (b.y + b.height)
    } else {
        0.0
    };
    // Weight vertical proximity slightly higher for multi-line paragraphs
    (dx * dx + (dy * 2.0) * (dy * 2.0)).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_synctex_and_performs_bidirectional_lookup() {
        let sample = "\
SyncTeX Version:1
Input:1:/tmp/main.tex
Magnification:1000
Unit:1
X Offset:0
Y Offset:0
{1
h1,12:4736286,9472573:19734528,786432,0
h1,28:4736286,18945146:19734528,786432,0
}1
";
        let index = parse_synctex_text(sample);
        assert_eq!(index.boxes.len(), 2);

        let fwd = forward_lookup(&index, 27).expect("expected forward box");
        assert_eq!(fwd.page, 1);
        assert_eq!(fwd.line, 28);

        let back = backward_lookup(&index, 1, fwd.x + 10.0, fwd.y + 4.0)
            .expect("expected backward line");
        assert_eq!(back, 28);
    }
}
