// The bar along the top, the menus (new game, statistics, settings, how to
// play) and the win's card, in imgui.
import std;
import math;
import vec;
import gfx;
import .rules;
import .art;
import .sfx;
import .store;
import .table;

var new_open = false;
var stats_open = false;
var settings_open = false;
var help_open = false;
var reset_open = false;
var pick_suits: i64 = 1;
var toasts = imgui::TextNotices { limit: 3, .. };
var ui_scale = 1.0;
var fullscreen_on = false;
const back_names = ["Midnight blue", "Crimson", "Emerald", "Royal purple", "Graphite"];
const felt_names = ["Classic green", "Ocean blue", "Burgundy", "Teal", "Slate"];

let BAR_H = 58.0;
let GOLD = 0xE2B54E;
let CREAM = 0xF4EFE2;

fn hud_height(w: f64, h: f64) -> f64 { BAR_H * scale_for(w, h) }
// The UI's size: to the window's height, and narrow enough for the bar.
fn scale_for(w: f64, h: f64) -> f64 { clamp(min(h / 900, w / 1400), 0.6, 2.2) }

fn any_screen_open() -> bool { new_open || stats_open || settings_open || help_open || reset_open }

fn open_screen(name: const u8[:]) {
    if name == "new" { pick_suits = settings.nsuits; new_open = true; }
    else if name == "stats" { stats_open = true; }
    else if name == "settings" { settings_open = true; fullscreen_on = gfx::fullscreen(); }
    else if name == "help" { help_open = true; }
}

fn init_hud() {
    imgui::theme(imgui::Palette {
        screen: gfx2d::rgb(0x0B1A12),
        surface: gfx2d::rgb(0x18212B),
        raised: gfx2d::rgb(0x27323F),
        hover: gfx2d::rgb(0x33404F),
        pressed: gfx2d::rgb(0x1F2833),
        line: gfx2d::rgb(0x3E4A5A),
        ink: gfx2d::rgb(CREAM),
        muted: gfx2d::rgb(0xA4ADB9),
        accent: gfx2d::rgb(0xD4A537),
        accent_hover: gfx2d::rgb(0xE6BC55),
        accent_ink: gfx2d::rgb(0x1E1606),
        backdrop: gfx2d::rgba(0x000000, 0.5),
        shadow: gfx2d::rgba(0x000000, 0.4),
        radius: 10.0,
        text_size: 17.0,
        title_size: 30.0,
        padding: float2 { 16.0, 9.0 },
        control: 22.0,
        transition: 0.12,
        ..
    });
    // The button that says what to do next, in gold.
    var b = imgui::class_style(imgui::BUTTON);
    let gold = gfx2d::rgb(0xD9AA3C);
    b.normal.bg = gold;
    b.normal.bg2 = gfx2d::rgb(0xB8862A);
    b.normal.gradient = 1;
    b.normal.ink = gfx2d::rgb(0x241A06);
    b.normal.border = gfx2d::rgb(0xF0CF78);
    b.hover.bg = gfx2d::rgb(0xEABE55);
    b.hover.bg2 = gfx2d::rgb(0xC9963A);
    b.hover.gradient = 1;
    b.hover.ink = b.normal.ink;
    b.hover.border = gfx2d::rgb(0xFFE29A);
    b.active.bg = gfx2d::rgb(0xB8862A);
    b.active.bg2 = gfx2d::rgb(0xA87A22);
    b.active.gradient = 1;
    b.active.ink = b.normal.ink;
    b.active.border = b.normal.border;
    b.focused.bg = gold;
    b.focused.bg2 = b.normal.bg2;
    b.focused.gradient = 1;
    b.focused.ink = b.normal.ink;
    b.disabled.bg = gold;
    b.disabled.ink = b.normal.ink;
    gold_button = imgui::add_class(b);
}
var gold_button = imgui::StyleClass { 0 };

fn fmt_time(out: u8[>..]&, secs: f64) {
    let s = secs as i64;
    let m = s / 60;
    let ss = s % 60;
    if m >= 60 {
        format(out, m / 60, ":");
        format_int(out, m % 60, 10, 2, '0');
    } else {
        format(out, m);
    }
    format(out, ":");
    format_int(out, ss, 10, 2, '0');
}

fn suits_name(n: i64) -> const u8[:] {
    if n == 1 { "1 Suit" } else if n == 2 { "2 Suits" } else { "4 Suits" }
}

fn draw_bar(w: f64, h: f64) {
    let bh = hud_height(w, h);
    gfx2d::box_shadow(0, 0, w, bh, 0, 18 * ui_scale, gfx2d::rgba(0x000000, 0.45));
    gfx2d::rect(0, 0, w, bh, gfx2d::linear(0, 0, 0, bh, gfx2d::rgba(0x1E2A36, 0.96), gfx2d::rgba(0x111820, 0.96)));
    gfx2d::rect(0, bh - 1.5 * ui_scale, w, 1.5 * ui_scale, gfx2d::rgba(GOLD, 0.55));
    gfx2d::rect(0, 0, w, 1 * ui_scale, gfx2d::rgba(0xFFFFFF, 0.08));
}

fn stat_box(label: const u8[:], value: const u8[:]) {
    imgui::box(label, imgui::column().align(imgui::CENTER).min_w(88)) {
        imgui::text(label, imgui::column().text_size(12).ink(gfx2d::rgb(0x9AA4B2)).letter_spacing(1.2));
        imgui::text(value, imgui::column().text_size(21).ink(gfx2d::rgb(CREAM)).font(sans));
    };
}

fn top_bar(w: f64) {
    let bar = imgui::row().width(w / ui_scale).height(BAR_H).padding(18, 0).gap(10).align(imgui::CENTER)
                          .place(imgui::START, imgui::START);
    imgui::box("bar", bar) {
        // The name, in gold.
        imgui::text("Spider", imgui::column().font(serif).text_size(28).ink(gfx2d::rgb(GOLD))
                                 .text_shadow(gfx2d::rgba(0x000000, 0.6), 0, 2, 2));
        imgui::text(suits_name(game.nsuits), imgui::column().text_size(13).ink(gfx2d::rgb(0xCFC6AE))
                                 .padding(9, 3).radius(9).bg(gfx2d::rgba(0xFFFFFF, 0.08)).border(1, gfx2d::rgba(GOLD, 0.35)));
        imgui::spacer();
        var tb: u8[>..] = [];
        fmt_time(tb, elapsed);
        stat_box("SCORE", str(game.score));
        stat_box("MOVES", str(game.moves));
        stat_box("TIME", tb);
        stat_box("DONE", str(game.found.len / 13, " / 8"));
        imgui::spacer();
        if imgui::button("New Game") { open_screen("new"); }
        if imgui::button("Undo", imgui::row().disabled(undo_stack.len == 0 || finished)) { undo(); }
        if imgui::button("Hint", imgui::row().disabled(finished)) { show_hint(); }
        if imgui::button(str("Deal (", (game.stock.len + 9) / 10, ")###deal"),
                         imgui::row().disabled(game.stock.len == 0 || finished)) { try_deal(); }
        imgui::spacer(imgui::row().width(6));
        if imgui::button("Statistics") { open_screen("stats"); }
        if imgui::button("Settings") { open_screen("settings"); }
        if imgui::button("?", imgui::row().min_w(40)) { open_screen("help"); }
    };
}

fn new_game_modal() {
    imgui::modal("new", new_open, imgui::column().width(500).gap(14).padding(28)) {
        imgui::text("New Game", imgui::column().skin(imgui::TITLE).font(serif).ink(gfx2d::rgb(GOLD)));
        imgui::text("How many suits?", imgui::MUTED);
        imgui::box("choices", imgui::column().gap(10).align(imgui::STRETCH).grow_w()) {
            let names = ["One suit", "Two suits", "Four suits"];
            let notes = ["All spades. Relaxed: most games can be won.",
                         "Spades and hearts. A real challenge.",
                         "Every suit. For experts: few games are won."];
            let values = [1, 2, 4];
            for k in 3 {
                let on = pick_suits == values[k];
                let st = stats[k];
                let d = imgui::column().padding(14, 10).radius(10).gap(3)
                                       .bg(if on { gfx2d::rgba(GOLD, 0.16) } else { gfx2d::rgba(0xFFFFFF, 0.04) })
                                       .border(if on { 2.0 } else { 1.0 }, if on { gfx2d::rgba(GOLD, 0.9) } else { gfx2d::rgba(0xFFFFFF, 0.12) });
                let clicked = imgui::button_with(names[k], d) {
                    imgui::box(imgui::row().gap(10).align(imgui::CENTER)) {
                        imgui::text(names[k], imgui::column().text_size(19).font(sans)
                                                  .ink(if on { gfx2d::rgb(GOLD) } else { gfx2d::rgb(CREAM) }));
                        imgui::spacer();
                        if st.played > 0 {
                            imgui::textf(imgui::column().text_size(13).ink(gfx2d::rgb(0x9AA4B2))) { out =>
                                format(out, st.won, " of ", st.played, " won");
                            };
                        }
                    };
                    imgui::text(notes[k], imgui::column().text_size(14).ink(gfx2d::rgb(0xA4ADB9)));
                };
                if clicked {
                    pick_suits = values[k];
                    play(snd_click, 0.6);
                }
            }
        };
        imgui::box(imgui::row().gap(10).grow_w().align(imgui::CENTER)) {
            if imgui::button("Replay this deal") {
                new_open = false;
                start_game(game.nsuits, game.seed);
            }
            imgui::spacer();
            if imgui::button("Cancel") { new_open = false; }
            if imgui::button("Deal", imgui::row().skin(gold_button).min_w(110)) {
                new_open = false;
                settings.nsuits = pick_suits;
                start_game(pick_suits, random_seed());
            }
        };
    };
}

fn stats_modal() {
    imgui::modal("stats", stats_open, imgui::column().width(620).gap(16).padding(28)) {
        imgui::text("Statistics", imgui::column().skin(imgui::TITLE).font(serif).ink(gfx2d::rgb(GOLD)));
        imgui::box(imgui::grid(4).gap(14, 10)) {
            imgui::text("");
            for k in 3 {
                imgui::text(suits_name(if k == 0 { 1 } else if k == 1 { 2 } else { 4 }),
                            imgui::column().font(sans).ink(gfx2d::rgb(GOLD)).self_align(imgui::END));
            }
            let labels = ["Games played", "Games won", "Win rate", "Best score", "Fastest win", "Fewest moves",
                          "Current streak", "Longest streak"];
            for row in 8 {
                imgui::text(labels[row], imgui::MUTED);
                for k in 3 {
                    let st = stats[k];
                    imgui::textf(imgui::column().self_align(imgui::END)) { out =>
                        match row {
                            0 => format(out, st.played),
                            1 => format(out, st.won),
                            2 => { if st.played > 0 { format(out, (st.won * 100 + st.played / 2) / st.played, "%"); } else { format(out, "-"); } },
                            3 => { if st.won > 0 { format(out, st.best_score); } else { format(out, "-"); } },
                            4 => { if st.best_time > 0 { fmt_time(out, st.best_time); } else { format(out, "-"); } },
                            5 => { if st.fewest_moves > 0 { format(out, st.fewest_moves); } else { format(out, "-"); } },
                            6 => {
                                if st.streak > 0 { format(out, st.streak, if st.streak == 1 { " win" } else { " wins" }); }
                                else if st.streak < 0 { format(out, -st.streak, if st.streak == -1 { " loss" } else { " losses" }); }
                                else { format(out, "-"); }
                            },
                            _ => format(out, st.best_streak),
                        }
                    };
                }
            }
        };
        imgui::box(imgui::row().gap(10).grow_w()) {
            if imgui::button("Reset...") { reset_open = true; }
            imgui::spacer();
            if imgui::button("Close", imgui::row().skin(gold_button).min_w(110)) { stats_open = false; }
        };
    };
    imgui::modal("reset", reset_open, imgui::column().width(420).gap(16).padding(26)) {
        imgui::text("Reset statistics?", imgui::column().skin(imgui::TITLE).text_size(24));
        imgui::text("Every game played and won, at every difficulty, is forgotten.",
                    imgui::column().skin(imgui::MUTED).wrap().grow_w());
        imgui::box(imgui::row().gap(10).justify(imgui::END).grow_w()) {
            if imgui::button("Keep them") { reset_open = false; }
            if imgui::button("Reset") {
                for k in 3 { stats[k] = Stats { .. }; }
                save_settings();
                reset_open = false;
            }
        };
    };
}

fn settings_modal() {
    let was_open = settings_open;
    imgui::modal("settings", settings_open, imgui::column().width(520).gap(16).padding(28)) {
        imgui::text("Settings", imgui::column().skin(imgui::TITLE).font(serif).ink(gfx2d::rgb(GOLD)));
        imgui::box(imgui::grid(2).gap(16, 14)) {
            imgui::text("Card back", imgui::column().self_align(imgui::CENTER));
            imgui::dropdown("##back", back_names, settings.back, imgui::row().grow_w());
            imgui::text("Table", imgui::column().self_align(imgui::CENTER));
            imgui::dropdown("##felt", felt_names, settings.felt, imgui::row().grow_w());
            imgui::text("Volume", imgui::column().self_align(imgui::CENTER));
            imgui::slider("##volume", settings.volume, 0, 1, 0.05, imgui::row().grow_w().disabled(!settings.sound));
            imgui::text("Animation speed", imgui::column().self_align(imgui::CENTER));
            imgui::slider("##speed", settings.speed, 0.5, 2.0, 0.25, imgui::row().grow_w());
        };
        imgui::separator();
        imgui::toggle("Sound effects", settings.sound);
        if imgui::toggle("Full screen (F11)", fullscreen_on) { gfx::set_fullscreen(fullscreen_on); }
        imgui::checkbox("Allow dealing with an empty column", settings.empty_deal);
        imgui::box(imgui::row().justify(imgui::END).grow_w()) {
            if imgui::button("Done", imgui::row().skin(gold_button).min_w(110)) { settings_open = false; }
        };
    };
    if was_open && !settings_open { save_settings(); }
}

fn help_modal() {
    imgui::modal("help", help_open, imgui::column().width(640).gap(12).padding(28)) {
        imgui::text("How to play", imgui::column().skin(imgui::TITLE).font(serif).ink(gfx2d::rgb(GOLD)));
        let body = imgui::column().wrap().grow_w().ink(gfx2d::rgb(0xDCD6C8));
        imgui::text("Clear the table by building eight runs, each from King down to Ace in a single suit. A finished run leaves the table by itself.", body);
        imgui::text("Any card can go onto a card one rank higher, whatever its suit. But a group of cards can only be moved together when they are all the same suit and in order.", body);
        imgui::text("Any card or group can go into an empty column. When you run out of moves, click the stock in the bottom right corner to deal one more card onto every column; every column must have a card first.", body);
        imgui::text("Drag cards with the mouse, or just click a card to send it to the best place.", body);
        imgui::separator();
        imgui::box(imgui::grid(2).gap(24, 6)) {
            let keys = ["Ctrl+Z, Backspace", "Undo", "H", "Hint (press again for the next)", "D", "Deal a new row",
                        "N", "New game", "F11", "Full screen"];
            for k in 5 {
                imgui::text(keys[2 * k], imgui::column().font(sans).ink(gfx2d::rgb(GOLD)));
                imgui::text(keys[2 * k + 1], imgui::MUTED);
            }
        };
        imgui::text("Scoring: you start with 500 points. Every move or deal costs one, and every finished run earns 100.",
                    imgui::column().skin(imgui::MUTED).wrap().grow_w().text_size(14));
        imgui::box(imgui::row().justify(imgui::END).grow_w()) {
            if imgui::button("Close", imgui::row().skin(gold_button).min_w(110)) { help_open = false; }
        };
    };
}

fn win_card() {
    guard finished && now > won_at + 1.6;
    let st = stats[difficulty_index(game.nsuits)];
    let d = imgui::column().width(440).gap(12).padding(30).align(imgui::CENTER).radius(18)
                           .bg(gfx2d::rgba(0x18212B, 0.94), gfx2d::rgba(0x0F151C, 0.94))
                           .border(2, gfx2d::rgba(GOLD, 0.8)).shadow(gfx2d::rgba(0x000000, 0.6), 30, 0, 12)
                           .place(imgui::CENTER, imgui::CENTER)
                           .enter(imgui::pop_in(0.7, imgui::spring(300, 18)));
    imgui::box("won", d) {
        imgui::text("You won!", imgui::column().font(serif).text_size(46).ink(gfx2d::rgb(GOLD))
                                   .text_shadow(gfx2d::rgba(0x000000, 0.7), 0, 3, 4)
                                   .text_fx(imgui::FX_WAVE, 0, 0, 0, 0));
        imgui::textf(imgui::column().ink(gfx2d::rgb(0xCFC6AE))) { out => format(out, suits_name(game.nsuits)); };
        imgui::box(imgui::row().gap(28).padding(0, 10)) {
            var tb: u8[>..] = [];
            fmt_time(tb, elapsed);
            stat_box("SCORE", str(game.score));
            stat_box("MOVES", str(game.moves));
            stat_box("TIME", tb);
        };
        imgui::textf(imgui::column().skin(imgui::MUTED).text_size(15)) { out =>
            format(out, "Won ", st.won, " of ", st.played);
            if st.streak > 1 { format(out, "  ·  ", st.streak, " in a row"); }
        };
        imgui::box(imgui::row().gap(12).padding(0, 8, 0, 0)) {
            if imgui::button("Statistics") { open_screen("stats"); }
            if imgui::button("Play again", imgui::row().skin(gold_button).min_w(140)) { open_screen("new"); }
        };
    };
}

fn draw_hud(w: f64, h: f64, dt: f64) {
    ui_scale = scale_for(w, h);
    imgui::set_scale(ui_scale);
    draw_bar(w, h);
    if message.len > 0 {
        imgui::notify(toasts, message, 2.8);
        message.clear();
    }
    imgui::frame(dt) {
        top_bar(w);
        win_card();
        imgui::notices(toasts, imgui::column().gap(8).align(imgui::CENTER).place(imgui::CENTER, imgui::END).offset(0, -140));
        new_game_modal();
        stats_modal();
        settings_modal();
        help_modal();
    };
}
