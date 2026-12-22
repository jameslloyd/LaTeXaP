//! Native macOS AppKit (`NSMenu` / `NSMenuItem`) top application menu bar:
//! `LaTeXaP`, `File`, `Edit`, `Typeset & LaTeX3`, `View`, `GitHub`, `Window`, and `Help`.

use crate::menu_commands::MenuCommand;
use crossbeam_channel::Sender;
use latexap_core::{
    find_spell::SpellLanguage,
    templates::{CODE_SNIPPETS, STARTER_TEMPLATES},
    themes::EditorTheme,
};
use objc2::{
    define_class, msg_send,
    rc::Retained,
    runtime::{AnyObject, NSObject, Sel},
    sel, MainThreadOnly,
};
use objc2_app_kit::{NSApplication, NSEventModifierFlags, NSMenu, NSMenuItem};
use objc2_foundation::{ns_string, MainThreadMarker, NSString};
use parking_lot::Mutex;
use std::sync::OnceLock;

struct MenuDispatchTable {
    commands: Vec<MenuCommand>,
    tx: Sender<MenuCommand>,
    ctx: egui::Context,
}

static MENU_DISPATCH: OnceLock<Mutex<MenuDispatchTable>> = OnceLock::new();

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "LaTeXaPMenuActionTarget"]
    struct MenuActionTarget;

    impl MenuActionTarget {
        #[unsafe(method(handleMenuItem:))]
        fn handle_menu_item(&self, sender: &NSMenuItem) {
            let idx = sender.tag();
            if idx < 0 {
                return;
            }
            if let Some(lock) = MENU_DISPATCH.get() {
                let guard = lock.lock();
                if let Some(cmd) = guard.commands.get(idx as usize).cloned() {
                    let _ = guard.tx.send(cmd);
                    guard.ctx.request_repaint();
                }
            }
        }
    }
);

impl MenuActionTarget {
    fn new(mtm: MainThreadMarker) -> Retained<Self> {
        unsafe { msg_send![mtm.alloc::<Self>(), init] }
    }
}

struct MenuBuilder {
    mtm: MainThreadMarker,
    target_ptr: &'static AnyObject,
    commands: Vec<MenuCommand>,
}

impl MenuBuilder {
    fn new_menu(&self, title: &str) -> Retained<NSMenu> {
        let ns = NSString::from_str(title);
        NSMenu::initWithTitle(self.mtm.alloc(), &ns)
    }

    fn add_top_submenu(&self, menubar: &NSMenu, title: &str) -> Retained<NSMenu> {
        let top_item = NSMenuItem::new(self.mtm);
        let submenu = self.new_menu(title);
        top_item.setSubmenu(Some(&submenu));
        menubar.addItem(&top_item);
        submenu
    }

    fn add_submenu(&self, parent: &NSMenu, title: &str) -> Retained<NSMenu> {
        let ns_title = NSString::from_str(title);
        let item = unsafe {
            NSMenuItem::initWithTitle_action_keyEquivalent(
                self.mtm.alloc(),
                &ns_title,
                None,
                ns_string!(""),
            )
        };
        let submenu = self.new_menu(title);
        item.setSubmenu(Some(&submenu));
        parent.addItem(&item);
        submenu
    }

    fn add_separator(&self, menu: &NSMenu) {
        menu.addItem(&NSMenuItem::separatorItem(self.mtm));
    }

    fn add_native_selector(
        &self,
        menu: &NSMenu,
        title: &str,
        selector: Sel,
        key: &str,
        mods: Option<NSEventModifierFlags>,
    ) {
        let ns_title = NSString::from_str(title);
        let ns_key = NSString::from_str(key);
        let item = unsafe {
            NSMenuItem::initWithTitle_action_keyEquivalent(
                self.mtm.alloc(),
                &ns_title,
                Some(selector),
                &ns_key,
            )
        };
        if let Some(m) = mods {
            item.setKeyEquivalentModifierMask(m);
        }
        menu.addItem(&item);
    }

    fn add_cmd(
        &mut self,
        menu: &NSMenu,
        title: &str,
        cmd: MenuCommand,
        key: &str,
        mods: Option<NSEventModifierFlags>,
    ) {
        let tag = self.commands.len() as isize;
        self.commands.push(cmd);

        let ns_title = NSString::from_str(title);
        let ns_key = NSString::from_str(key);
        let item = unsafe {
            NSMenuItem::initWithTitle_action_keyEquivalent(
                self.mtm.alloc(),
                &ns_title,
                Some(sel!(handleMenuItem:)),
                &ns_key,
            )
        };
        item.setTag(tag);
        unsafe {
            item.setTarget(Some(self.target_ptr));
        }
        if let Some(m) = mods {
            item.setKeyEquivalentModifierMask(m);
        }
        menu.addItem(&item);
    }
}

/// Installs the complete native macOS top menu bar (`LaTeXaP`, `File`, `Edit`, `Typeset & LaTeX3`,
/// `View`, `GitHub`, `Window`, `Help`) into `NSApplication::sharedApplication`.
pub fn install_native_menubar(ctx: egui::Context, tx: Sender<MenuCommand>) {
    let Some(mtm) = MainThreadMarker::new() else {
        return;
    };
    let app = NSApplication::sharedApplication(mtm);

    // Leak the singleton Objective-C target once so weak `NSMenuItem.target` references remain valid forever.
    let target = MenuActionTarget::new(mtm);
    let raw_target: *const MenuActionTarget = Retained::into_raw(target);
    let target_any: &'static AnyObject = unsafe { &*(raw_target.cast::<AnyObject>()) };

    let mut b = MenuBuilder {
        mtm,
        target_ptr: target_any,
        commands: Vec::with_capacity(96),
    };

    let cmd_m = NSEventModifierFlags::Command;
    let cmd_shift = NSEventModifierFlags::Command | NSEventModifierFlags::Shift;
    let cmd_opt = NSEventModifierFlags::Command | NSEventModifierFlags::Option;
    let cmd_ctrl = NSEventModifierFlags::Command | NSEventModifierFlags::Control;
    let cmd_opt_shift =
        NSEventModifierFlags::Command | NSEventModifierFlags::Option | NSEventModifierFlags::Shift;

    let menubar = NSMenu::new(mtm);

    // -------------------------------------------------------------------------
    // 1. LaTeXaP (Application Menu)
    // -------------------------------------------------------------------------
    let app_menu = b.add_top_submenu(&menubar, "LaTeXaP");
    b.add_native_selector(
        &app_menu,
        "About LaTeXaP",
        sel!(orderFrontStandardAboutPanel:),
        "",
        None,
    );
    b.add_cmd(
        &app_menu,
        "Check for Updates...",
        MenuCommand::CheckForUpdates,
        "",
        None,
    );
    b.add_cmd(
        &app_menu,
        "GitHub Repository (jameslloyd/LaTeXaP)...",
        MenuCommand::OpenRepositoryWebsite,
        "",
        None,
    );
    b.add_separator(&app_menu);

    let services_menu = b.add_submenu(&app_menu, "Services");
    app.setServicesMenu(Some(&services_menu));
    b.add_separator(&app_menu);

    b.add_native_selector(&app_menu, "Hide LaTeXaP", sel!(hide:), "h", Some(cmd_m));
    b.add_native_selector(
        &app_menu,
        "Hide Others",
        sel!(hideOtherApplications:),
        "h",
        Some(cmd_opt),
    );
    b.add_native_selector(
        &app_menu,
        "Show All",
        sel!(unhideAllApplications:),
        "",
        None,
    );
    b.add_separator(&app_menu);
    b.add_native_selector(&app_menu, "Quit LaTeXaP", sel!(terminate:), "q", Some(cmd_m));

    // -------------------------------------------------------------------------
    // 2. File
    // -------------------------------------------------------------------------
    let file_menu = b.add_top_submenu(&menubar, "File");
    b.add_cmd(
        &file_menu,
        "New Blank Document",
        MenuCommand::NewBlank,
        "n",
        Some(cmd_m),
    );
    b.add_cmd(
        &file_menu,
        "New Academic Paper Wizard...",
        MenuCommand::NewPaperWizard,
        "n",
        Some(cmd_shift),
    );
    let tpl_submenu = b.add_submenu(&file_menu, "New from Starter Template");
    for tpl in STARTER_TEMPLATES {
        b.add_cmd(
            &tpl_submenu,
            tpl.name,
            MenuCommand::LoadTemplate(tpl.id),
            "",
            None,
        );
    }
    b.add_cmd(
        &file_menu,
        "Open LaTeX File...",
        MenuCommand::OpenFile,
        "o",
        Some(cmd_m),
    );
    b.add_separator(&file_menu);
    b.add_cmd(&file_menu, "Save", MenuCommand::Save, "s", Some(cmd_m));
    b.add_cmd(
        &file_menu,
        "Save & Commit with Message...",
        MenuCommand::SaveWithCommitMessage,
        "s",
        Some(cmd_opt),
    );
    b.add_cmd(
        &file_menu,
        "Save As...",
        MenuCommand::SaveAs,
        "s",
        Some(cmd_shift),
    );
    b.add_separator(&file_menu);
    b.add_cmd(
        &file_menu,
        "Export PDF...",
        MenuCommand::ExportPdf,
        "e",
        Some(cmd_shift),
    );
    b.add_cmd(
        &file_menu,
        "Export Submission Bundle (.zip)...",
        MenuCommand::ExportSubmissionZip,
        "e",
        Some(cmd_opt_shift),
    );

    // -------------------------------------------------------------------------
    // 3. Edit
    // -------------------------------------------------------------------------
    let edit_menu = b.add_top_submenu(&menubar, "Edit");
    b.add_cmd(&edit_menu, "Undo", MenuCommand::Undo, "z", Some(cmd_m));
    b.add_cmd(&edit_menu, "Redo", MenuCommand::Redo, "z", Some(cmd_shift));
    b.add_separator(&edit_menu);
    b.add_cmd(&edit_menu, "Cut", MenuCommand::Cut, "x", Some(cmd_m));
    b.add_cmd(&edit_menu, "Copy", MenuCommand::Copy, "c", Some(cmd_m));
    b.add_cmd(&edit_menu, "Paste", MenuCommand::Paste, "v", Some(cmd_m));
    b.add_cmd(
        &edit_menu,
        "Select All",
        MenuCommand::SelectAll,
        "a",
        Some(cmd_m),
    );
    b.add_separator(&edit_menu);
    b.add_cmd(&edit_menu, "Find...", MenuCommand::Find, "f", Some(cmd_m));
    b.add_cmd(
        &edit_menu,
        "Find and Replace...",
        MenuCommand::FindReplace,
        "f",
        Some(cmd_opt),
    );
    b.add_cmd(
        &edit_menu,
        "Find Next",
        MenuCommand::FindNext,
        "g",
        Some(cmd_m),
    );
    b.add_cmd(
        &edit_menu,
        "Find Previous",
        MenuCommand::FindPrevious,
        "g",
        Some(cmd_shift),
    );
    b.add_separator(&edit_menu);
    b.add_cmd(
        &edit_menu,
        "Toggle % Line Comment",
        MenuCommand::ToggleComment,
        "/",
        Some(cmd_m),
    );
    b.add_cmd(
        &edit_menu,
        "Toggle Word Wrap",
        MenuCommand::ToggleWordWrap,
        "z",
        Some(NSEventModifierFlags::Option),
    );
    let fmt_submenu = b.add_submenu(&edit_menu, "LaTeX Formatting");
    b.add_cmd(
        &fmt_submenu,
        "Bold (\\textbf{...})",
        MenuCommand::WrapBold,
        "b",
        Some(cmd_ctrl),
    );
    b.add_cmd(
        &fmt_submenu,
        "Italic / Emphasis (\\emph{...})",
        MenuCommand::WrapItalic,
        "i",
        Some(cmd_m),
    );
    b.add_cmd(
        &fmt_submenu,
        "Monospace (\\texttt{...})",
        MenuCommand::WrapMono,
        "m",
        Some(cmd_shift),
    );
    b.add_cmd(
        &fmt_submenu,
        "Inline Math ($...$)",
        MenuCommand::WrapInlineMath,
        "m",
        Some(cmd_ctrl),
    );
    b.add_cmd(
        &fmt_submenu,
        "Display Equation (\\[...\\])",
        MenuCommand::InsertDisplayEquation,
        "",
        None,
    );
    b.add_separator(&edit_menu);
    b.add_cmd(
        &edit_menu,
        "Check Document Spelling...",
        MenuCommand::OpenSpellBar,
        ";",
        Some(cmd_shift),
    );

    // -------------------------------------------------------------------------
    // 4. Typeset & LaTeX3
    // -------------------------------------------------------------------------
    let typeset_menu = b.add_top_submenu(&menubar, "Typeset & LaTeX3");
    b.add_cmd(
        &typeset_menu,
        "Compile Now (Tectonic)",
        MenuCommand::CompileNow,
        "b",
        Some(cmd_m),
    );
    b.add_cmd(
        &typeset_menu,
        "Toggle Live Auto-Compile",
        MenuCommand::ToggleAutoCompile,
        "",
        None,
    );
    b.add_separator(&typeset_menu);
    b.add_cmd(
        &typeset_menu,
        "Quick Citation Picker...",
        MenuCommand::CitationPicker,
        "k",
        Some(cmd_shift),
    );
    b.add_cmd(
        &typeset_menu,
        "Visual Math, Matrix, Table & Chart Studio...",
        MenuCommand::VisualToolsStudio,
        "",
        None,
    );
    b.add_cmd(
        &typeset_menu,
        "Insert Figure / Subfigures...",
        MenuCommand::InsertFigureModal,
        "",
        None,
    );
    b.add_cmd(
        &typeset_menu,
        "Forward SyncTeX (Editor → PDF)",
        MenuCommand::ForwardSyncTeX,
        "j",
        Some(cmd_shift),
    );
    b.add_cmd(
        &typeset_menu,
        "Toggle Follow Cursor in PDF Preview",
        MenuCommand::ToggleFollowCursor,
        "j",
        Some(cmd_opt),
    );
    b.add_cmd(
        &typeset_menu,
        "Toggle Diagnostics Console",
        MenuCommand::ToggleConsole,
        "l",
        Some(cmd_shift),
    );
    b.add_separator(&typeset_menu);
    let snip_submenu = b.add_submenu(&typeset_menu, "Insert LaTeX3 (expl3 / xparse) Snippet");
    for (idx, snip) in CODE_SNIPPETS.iter().enumerate() {
        b.add_cmd(
            &snip_submenu,
            snip.title,
            MenuCommand::InsertSnippet(idx),
            "",
            None,
        );
    }

    // -------------------------------------------------------------------------
    // 5. View
    // -------------------------------------------------------------------------
    let view_menu = b.add_top_submenu(&menubar, "View");
    b.add_cmd(
        &view_menu,
        "Toggle Left Sidebar",
        MenuCommand::ToggleSidebar,
        "",
        None,
    );
    b.add_cmd(
        &view_menu,
        "Toggle PDF Preview",
        MenuCommand::TogglePdfPreview,
        "p",
        Some(cmd_shift),
    );
    b.add_cmd(
        &view_menu,
        "Toggle Diagnostics Console",
        MenuCommand::ToggleConsole,
        "",
        None,
    );
    b.add_cmd(
        &view_menu,
        "Toggle Ribbon Deck",
        MenuCommand::ToggleRibbon,
        "",
        None,
    );
    b.add_separator(&view_menu);

    let theme_submenu = b.add_submenu(&view_menu, "Editor Theme");
    for theme in EditorTheme::ALL {
        b.add_cmd(
            &theme_submenu,
            theme.display_name(),
            MenuCommand::SetTheme(theme),
            "",
            None,
        );
    }

    b.add_cmd(
        &view_menu,
        "Toggle Prose Spellcheck",
        MenuCommand::ToggleSpellcheck,
        ";",
        Some(cmd_opt),
    );
    let lang_submenu = b.add_submenu(&view_menu, "Spellcheck Dictionary");
    for lang in SpellLanguage::ALL {
        b.add_cmd(
            &lang_submenu,
            lang.label(),
            MenuCommand::SetSpellLanguage(lang),
            "",
            None,
        );
    }
    b.add_cmd(
        &view_menu,
        "Academic Targets & Rubric...",
        MenuCommand::OpenRubricModal,
        "",
        None,
    );
    b.add_separator(&view_menu);

    b.add_cmd(
        &view_menu,
        "Add Custom Font...",
        MenuCommand::ImportCustomFont,
        "",
        None,
    );
    b.add_cmd(
        &view_menu,
        "Manage Fonts...",
        MenuCommand::ManageFonts,
        "f",
        Some(cmd_shift),
    );
    b.add_separator(&view_menu);

    b.add_cmd(
        &view_menu,
        "Increase Editor Font Size",
        MenuCommand::IncreaseFontSize,
        "=",
        Some(cmd_m),
    );
    b.add_cmd(
        &view_menu,
        "Decrease Editor Font Size",
        MenuCommand::DecreaseFontSize,
        "-",
        Some(cmd_m),
    );
    b.add_separator(&view_menu);

    b.add_cmd(
        &view_menu,
        "Zoom In PDF Preview",
        MenuCommand::ZoomInPdf,
        "=",
        Some(cmd_opt),
    );
    b.add_cmd(
        &view_menu,
        "Zoom Out PDF Preview",
        MenuCommand::ZoomOutPdf,
        "-",
        Some(cmd_opt),
    );
    b.add_cmd(
        &view_menu,
        "Zoom PDF Preview to Fit",
        MenuCommand::ZoomFitPdf,
        "0",
        Some(cmd_opt),
    );

    // -------------------------------------------------------------------------
    // 6. GitHub
    // -------------------------------------------------------------------------
    let gh_menu = b.add_top_submenu(&menubar, "GitHub");
    b.add_cmd(
        &gh_menu,
        "Connect GitHub Repository...",
        MenuCommand::ConnectGitHub,
        "g",
        Some(cmd_shift),
    );
    b.add_cmd(
        &gh_menu,
        "Sync with GitHub",
        MenuCommand::SyncGitHub,
        "",
        None,
    );
    b.add_cmd(
        &gh_menu,
        "Project Commit History...",
        MenuCommand::CommitHistory,
        "h",
        Some(cmd_opt),
    );

    // -------------------------------------------------------------------------
    // 7. Window
    // -------------------------------------------------------------------------
    let win_menu = b.add_top_submenu(&menubar, "Window");
    b.add_native_selector(
        &win_menu,
        "Minimize",
        sel!(performMiniaturize:),
        "m",
        Some(cmd_m),
    );
    b.add_native_selector(&win_menu, "Zoom", sel!(performZoom:), "", None);
    b.add_separator(&win_menu);
    b.add_native_selector(
        &win_menu,
        "Bring All to Front",
        sel!(arrangeInFront:),
        "",
        None,
    );
    app.setWindowsMenu(Some(&win_menu));

    // -------------------------------------------------------------------------
    // 8. Help
    // -------------------------------------------------------------------------
    let help_menu = b.add_top_submenu(&menubar, "Help");
    b.add_native_selector(
        &help_menu,
        &format!("LaTeXaP Version {} (Native Rust & Metal)", env!("CARGO_PKG_VERSION")),
        sel!(orderFrontStandardAboutPanel:),
        "",
        None,
    );
    b.add_cmd(
        &help_menu,
        "Performance & Architecture HUD",
        MenuCommand::OpenPerformanceHud,
        "",
        None,
    );
    b.add_cmd(
        &help_menu,
        "Check for Updates...",
        MenuCommand::CheckForUpdates,
        "",
        None,
    );
    b.add_separator(&help_menu);
    b.add_cmd(
        &help_menu,
        "LaTeXaP on GitHub (https://github.com/jameslloyd/LaTeXaP)",
        MenuCommand::OpenRepositoryWebsite,
        "",
        None,
    );
    app.setHelpMenu(Some(&help_menu));

    let table = MenuDispatchTable {
        commands: b.commands,
        tx,
        ctx,
    };
    if let Some(existing) = MENU_DISPATCH.get() {
        *existing.lock() = table;
    } else {
        let _ = MENU_DISPATCH.set(Mutex::new(table));
    }

    app.setMainMenu(Some(&menubar));
}
