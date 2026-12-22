//! All 8 curated LaTeXaP editor themes + UI chrome palettes with exact RGB/RGBA values.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Rgba {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: u8,
}

impl Rgba {
    pub const fn rgb(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b, a: 255 }
    }

    pub const fn rgba(r: u8, g: u8, b: u8, a: u8) -> Self {
        Self { r, g, b, a }
    }

    pub const fn with_alpha(self, a: u8) -> Self {
        Self {
            r: self.r,
            g: self.g,
            b: self.b,
            a,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
pub enum EditorTheme {
    StudioLight,
    SolarizedLight,
    SepiaPaper,
    #[default]
    StudioDark,
    Dracula,
    MonokaiPro,
    Nord,
    SolarizedDark,
}

impl EditorTheme {
    pub const ALL: [EditorTheme; 8] = [
        Self::StudioLight,
        Self::SolarizedLight,
        Self::SepiaPaper,
        Self::StudioDark,
        Self::Dracula,
        Self::MonokaiPro,
        Self::Nord,
        Self::SolarizedDark,
    ];

    pub const LIGHT_THEMES: [EditorTheme; 3] = [
        Self::StudioLight,
        Self::SolarizedLight,
        Self::SepiaPaper,
    ];

    pub const DARK_THEMES: [EditorTheme; 5] = [
        Self::StudioDark,
        Self::Dracula,
        Self::MonokaiPro,
        Self::Nord,
        Self::SolarizedDark,
    ];

    pub const fn display_name(self) -> &'static str {
        match self {
            Self::StudioLight => "Studio Light",
            Self::SolarizedLight => "Solarized Light",
            Self::SepiaPaper => "Sepia Paper",
            Self::StudioDark => "Studio Dark",
            Self::Dracula => "Dracula",
            Self::MonokaiPro => "Monokai Pro",
            Self::Nord => "Nord",
            Self::SolarizedDark => "Solarized Dark",
        }
    }

    pub const fn short_name(self) -> &'static str {
        match self {
            Self::StudioLight => "Light",
            Self::SolarizedLight => "Solarized L",
            Self::SepiaPaper => "Sepia",
            Self::StudioDark => "Dark",
            Self::Dracula => "Dracula",
            Self::MonokaiPro => "Monokai",
            Self::Nord => "Nord",
            Self::SolarizedDark => "Solarized D",
        }
    }

    pub const fn is_light(self) -> bool {
        matches!(
            self,
            Self::StudioLight | Self::SolarizedLight | Self::SepiaPaper
        )
    }

    pub const fn palette(self) -> EditorColorPalette {
        match self {
            Self::StudioLight => EditorColorPalette {
                is_light: true,
                editor_bg: Rgba::rgb(0xFF, 0xFF, 0xFF),
                base_text: Rgba::rgb(0x0F, 0x17, 0x2A),
                caret: Rgba::rgb(0x28, 0x35, 0x93),
                selection_bg: Rgba::rgba(189, 217, 255, 166),
                active_line_bg: Rgba::rgb(0xF0, 0xF5, 0xFC),
                ghost_text: Rgba::rgb(0x85, 0x94, 0xAD),
                gutter_bg: Rgba::rgb(0xF1, 0xF5, 0xF9),
                gutter_border: Rgba::rgb(0xD1, 0xD9, 0xE6),
                gutter_active_bg: Rgba::rgb(0xE0, 0xE8, 0xF5),
                gutter_label: Rgba::rgb(0x64, 0x73, 0x8C),
                gutter_active_label: Rgba::rgb(0x0F, 0x17, 0x2A),
                comment: Rgba::rgb(0x45, 0x59, 0x73),
                command: Rgba::rgb(0x03, 0x5C, 0xAD),
                expl3: Rgba::rgb(0x6B, 0x21, 0xBD),
                math: Rgba::rgb(0x0A, 0x73, 0x66),
                env_cmd: Rgba::rgb(0x1C, 0x40, 0xC2),
                env_arg: Rgba::rgb(0xB5, 0x45, 0x08),
                param: Rgba::rgb(0xBF, 0x12, 0x3D),
                accent: Rgba::rgb(0x39, 0x49, 0xAB),
            },
            Self::SolarizedLight => EditorColorPalette {
                is_light: true,
                editor_bg: Rgba::rgb(0xFD, 0xF6, 0xE3),
                base_text: Rgba::rgb(0x65, 0x7B, 0x83),
                caret: Rgba::rgb(0x07, 0x36, 0x42),
                selection_bg: Rgba::rgba(211, 203, 183, 166),
                active_line_bg: Rgba::rgb(0xEE, 0xE8, 0xD5),
                ghost_text: Rgba::rgb(0x93, 0xA1, 0xA1),
                gutter_bg: Rgba::rgb(0xEE, 0xE8, 0xD5),
                gutter_border: Rgba::rgb(0xD7, 0xD0, 0xBD),
                gutter_active_bg: Rgba::rgb(0xE2, 0xDB, 0xC6),
                gutter_label: Rgba::rgb(0x93, 0xA1, 0xA1),
                gutter_active_label: Rgba::rgb(0x07, 0x36, 0x42),
                comment: Rgba::rgb(0x93, 0xA1, 0xA1),
                command: Rgba::rgb(0x26, 0x8B, 0xD2),
                expl3: Rgba::rgb(0x6C, 0x71, 0xC4),
                math: Rgba::rgb(0x2A, 0xA1, 0x98),
                env_cmd: Rgba::rgb(0x85, 0x99, 0x00),
                env_arg: Rgba::rgb(0xCB, 0x4B, 0x16),
                param: Rgba::rgb(0xD3, 0x36, 0x82),
                accent: Rgba::rgb(0x26, 0x8B, 0xD2),
            },
            Self::SepiaPaper => EditorColorPalette {
                is_light: true,
                editor_bg: Rgba::rgb(0xFA, 0xF4, 0xE8),
                base_text: Rgba::rgb(0x2C, 0x22, 0x1E),
                caret: Rgba::rgb(0x2C, 0x22, 0x1E),
                selection_bg: Rgba::rgba(219, 198, 168, 166),
                active_line_bg: Rgba::rgb(0xF2, 0xE9, 0xD8),
                ghost_text: Rgba::rgb(0x9A, 0x8C, 0x7C),
                gutter_bg: Rgba::rgb(0xF3, 0xEB, 0xDC),
                gutter_border: Rgba::rgb(0xDE, 0xD2, 0xBE),
                gutter_active_bg: Rgba::rgb(0xE9, 0xDE, 0xCA),
                gutter_label: Rgba::rgb(0x87, 0x78, 0x69),
                gutter_active_label: Rgba::rgb(0x2C, 0x22, 0x1E),
                comment: Rgba::rgb(0x7E, 0x71, 0x62),
                command: Rgba::rgb(0x1C, 0x4E, 0x94),
                expl3: Rgba::rgb(0x68, 0x2A, 0x92),
                math: Rgba::rgb(0x14, 0x6C, 0x54),
                env_cmd: Rgba::rgb(0x7A, 0x2E, 0x0E),
                env_arg: Rgba::rgb(0xB0, 0x52, 0x0C),
                param: Rgba::rgb(0xA8, 0x1C, 0x30),
                accent: Rgba::rgb(0x7A, 0x2E, 0x0E),
            },
            Self::StudioDark => EditorColorPalette {
                is_light: false,
                editor_bg: Rgba::rgb(0x0D, 0x12, 0x17),
                base_text: Rgba::rgb(0xF0, 0xF5, 0xFC),
                caret: Rgba::rgb(0x4D, 0xB6, 0xAC),
                selection_bg: Rgba::rgba(46, 92, 166, 166),
                active_line_bg: Rgba::rgb(0x1A, 0x21, 0x30),
                ghost_text: Rgba::rgb(0x73, 0x85, 0x9E),
                gutter_bg: Rgba::rgb(0x16, 0x1B, 0x22),
                gutter_border: Rgba::rgb(0x33, 0x3D, 0x4D),
                gutter_active_bg: Rgba::rgb(0x24, 0x2E, 0x40),
                gutter_label: Rgba::rgb(0x8C, 0x9E, 0xB8),
                gutter_active_label: Rgba::rgb(0xF2, 0xF7, 0xFF),
                comment: Rgba::rgb(0x94, 0xA8, 0xBF),
                command: Rgba::rgb(0x78, 0xC2, 0xFF),
                expl3: Rgba::rgb(0xD6, 0xA6, 0xFF),
                math: Rgba::rgb(0x57, 0xDB, 0xC7),
                env_cmd: Rgba::rgb(0xA6, 0xB8, 0xFF),
                env_arg: Rgba::rgb(0xFF, 0xAD, 0x59),
                param: Rgba::rgb(0xFF, 0x7A, 0x94),
                accent: Rgba::rgb(0x4D, 0xB6, 0xAC),
            },
            Self::Dracula => EditorColorPalette {
                is_light: false,
                editor_bg: Rgba::rgb(0x28, 0x2A, 0x36),
                base_text: Rgba::rgb(0xF8, 0xF8, 0xF2),
                caret: Rgba::rgb(0xFF, 0x79, 0xC6),
                selection_bg: Rgba::rgba(68, 71, 90, 216),
                active_line_bg: Rgba::rgb(0x34, 0x37, 0x46),
                ghost_text: Rgba::rgb(0x76, 0x83, 0xA8),
                gutter_bg: Rgba::rgb(0x21, 0x22, 0x2C),
                gutter_border: Rgba::rgb(0x44, 0x47, 0x5A),
                gutter_active_bg: Rgba::rgb(0x34, 0x37, 0x46),
                gutter_label: Rgba::rgb(0x62, 0x72, 0xA4),
                gutter_active_label: Rgba::rgb(0xF8, 0xF8, 0xF2),
                comment: Rgba::rgb(0x62, 0x72, 0xA4),
                command: Rgba::rgb(0x8B, 0xE9, 0xFD),
                expl3: Rgba::rgb(0xBD, 0x93, 0xF9),
                math: Rgba::rgb(0xF1, 0xFA, 0x8C),
                env_cmd: Rgba::rgb(0xFF, 0x79, 0xC6),
                env_arg: Rgba::rgb(0x50, 0xFA, 0x7B),
                param: Rgba::rgb(0xFF, 0xB8, 0x6C),
                accent: Rgba::rgb(0xFF, 0x79, 0xC6),
            },
            Self::MonokaiPro => EditorColorPalette {
                is_light: false,
                editor_bg: Rgba::rgb(0x27, 0x28, 0x22),
                base_text: Rgba::rgb(0xF8, 0xF8, 0xF2),
                caret: Rgba::rgb(0xF8, 0xF8, 0xF0),
                selection_bg: Rgba::rgba(73, 72, 62, 216),
                active_line_bg: Rgba::rgb(0x34, 0x35, 0x2D),
                ghost_text: Rgba::rgb(0x8A, 0x87, 0x76),
                gutter_bg: Rgba::rgb(0x1F, 0x20, 0x1B),
                gutter_border: Rgba::rgb(0x3E, 0x3D, 0x32),
                gutter_active_bg: Rgba::rgb(0x34, 0x35, 0x2D),
                gutter_label: Rgba::rgb(0x90, 0x90, 0x8A),
                gutter_active_label: Rgba::rgb(0xF8, 0xF8, 0xF2),
                comment: Rgba::rgb(0x75, 0x71, 0x5E),
                command: Rgba::rgb(0x66, 0xD9, 0xEF),
                expl3: Rgba::rgb(0xAE, 0x81, 0xFF),
                math: Rgba::rgb(0xE6, 0xDB, 0x74),
                env_cmd: Rgba::rgb(0xF9, 0x26, 0x72),
                env_arg: Rgba::rgb(0xA6, 0xE2, 0x2E),
                param: Rgba::rgb(0xFD, 0x97, 0x1F),
                accent: Rgba::rgb(0xA6, 0xE2, 0x2E),
            },
            Self::Nord => EditorColorPalette {
                is_light: false,
                editor_bg: Rgba::rgb(0x2E, 0x34, 0x40),
                base_text: Rgba::rgb(0xD8, 0xDE, 0xE9),
                caret: Rgba::rgb(0x88, 0xC0, 0xD0),
                selection_bg: Rgba::rgba(67, 76, 94, 216),
                active_line_bg: Rgba::rgb(0x3B, 0x42, 0x52),
                ghost_text: Rgba::rgb(0x7B, 0x88, 0xA1),
                gutter_bg: Rgba::rgb(0x27, 0x2C, 0x36),
                gutter_border: Rgba::rgb(0x43, 0x4C, 0x5E),
                gutter_active_bg: Rgba::rgb(0x3B, 0x42, 0x52),
                gutter_label: Rgba::rgb(0x81, 0xA1, 0xC1),
                gutter_active_label: Rgba::rgb(0xEC, 0xEF, 0xF4),
                comment: Rgba::rgb(0x7B, 0x88, 0xA1),
                command: Rgba::rgb(0x88, 0xC0, 0xD0),
                expl3: Rgba::rgb(0xB4, 0x8E, 0xAD),
                math: Rgba::rgb(0xA3, 0xBE, 0x8C),
                env_cmd: Rgba::rgb(0x81, 0xA1, 0xC1),
                env_arg: Rgba::rgb(0xEB, 0xCB, 0x8B),
                param: Rgba::rgb(0xD0, 0x87, 0x70),
                accent: Rgba::rgb(0x88, 0xC0, 0xD0),
            },
            Self::SolarizedDark => EditorColorPalette {
                is_light: false,
                editor_bg: Rgba::rgb(0x00, 0x2B, 0x36),
                base_text: Rgba::rgb(0x93, 0xA1, 0xA1),
                caret: Rgba::rgb(0xFD, 0xF6, 0xE3),
                selection_bg: Rgba::rgba(7, 54, 66, 230),
                active_line_bg: Rgba::rgb(0x07, 0x36, 0x42),
                ghost_text: Rgba::rgb(0x58, 0x6E, 0x75),
                gutter_bg: Rgba::rgb(0x00, 0x23, 0x2C),
                gutter_border: Rgba::rgb(0x12, 0x48, 0x56),
                gutter_active_bg: Rgba::rgb(0x07, 0x36, 0x42),
                gutter_label: Rgba::rgb(0x58, 0x6E, 0x75),
                gutter_active_label: Rgba::rgb(0xEE, 0xE8, 0xD5),
                comment: Rgba::rgb(0x65, 0x7B, 0x83),
                command: Rgba::rgb(0x26, 0x8B, 0xD2),
                expl3: Rgba::rgb(0x6C, 0x71, 0xC4),
                math: Rgba::rgb(0x2A, 0xA1, 0x98),
                env_cmd: Rgba::rgb(0x85, 0x99, 0x00),
                env_arg: Rgba::rgb(0xCB, 0x4B, 0x16),
                param: Rgba::rgb(0xD3, 0x36, 0x82),
                accent: Rgba::rgb(0x2A, 0xA1, 0x98),
            },
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct EditorColorPalette {
    pub is_light: bool,
    pub editor_bg: Rgba,
    pub base_text: Rgba,
    pub caret: Rgba,
    pub selection_bg: Rgba,
    pub active_line_bg: Rgba,
    pub ghost_text: Rgba,
    pub gutter_bg: Rgba,
    pub gutter_border: Rgba,
    pub gutter_active_bg: Rgba,
    pub gutter_label: Rgba,
    pub gutter_active_label: Rgba,
    pub comment: Rgba,
    pub command: Rgba,
    pub expl3: Rgba,
    pub math: Rgba,
    pub env_cmd: Rgba,
    pub env_arg: Rgba,
    pub param: Rgba,
    pub accent: Rgba,
}

impl EditorColorPalette {
    pub const ERROR_RED: Rgba = Rgba::rgb(0xEF, 0x44, 0x44);
    pub const WARNING_AMBER: Rgba = Rgba::rgb(0xF5, 0x9E, 0x0B);
    pub const INFO_BLUE: Rgba = Rgba::rgb(0x3B, 0x82, 0xF6);
    pub const SUCCESS_TEAL: Rgba = Rgba::rgb(0x00, 0x89, 0x7B);
    pub const SYNCTEX_FILL: Rgba = Rgba::rgba(38, 166, 154, 72);
    pub const SYNCTEX_BORDER: Rgba = Rgba::rgb(0x00, 0x89, 0x7B);
}
