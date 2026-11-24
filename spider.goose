// Spider Solitaire, in Goose.
//
//   goose spider.goose                       play
//   goose build spider.goose && ./spider     build it, and play
//   goose spider.goose -- --frames 120 --screenshot shot.png [--seed 7] [--suits 2] [--demo]
//
// Drag a run of cards in one suit onto a card one higher, or click it to
// send it to the best place. Build each suit from king down to ace, and the
// run leaves the table. Click the stock (bottom right) to deal a new row.
//
// Keys: Ctrl+Z or Backspace undo, H hint, D deal, N new game, F11 full screen.
import std;
import os;
import math;
import vec;
import gfx from "../goose_gfx";
import audio;
import gfx2d from "../goose_gfx2d";
import imgui from "../goose_imgui";
import rules;
import art;
import sfx;
import store;
import table;
import hud;

fn main() {
    var frames = -1;
    var screenshot: u8[>..] = [];
    var seed: u64 = 0;
    var seed_given = false;
    var suits = -1;
    var demo = false;
    var shot_modal: u8[>..] = [];
    var shot_at: i64[>..] = [];
    var mouse_events: i64[4][>..] = [];
    var back_arg = -1;
    var keep_save = false;
    var keys_arg: u8[>..] = [];         // frame:Key,...: a key pressed at a frame, released at the next
    var felt_arg = -1;
    var win_w = 1440;
    var win_h = 900;         // --shots 100,200: a screenshot at each, named after --screenshot
    let argv = args();
    var i = 1;
    while i < argv.len {
        let a = argv[i];
        let has = i + 1 < argv.len;
        if a == "--frames" && has { frames = num(argv[i + 1]); i++; }
        else if a == "--screenshot" && has { screenshot.append(argv[i + 1]); i++; }
        else if a == "--seed" && has { let v, ok = parse_uint(argv[i + 1]); seed = v; seed_given = true; i++; }
        else if a == "--suits" && has { suits = num(argv[i + 1]); i++; }
        else if a == "--show" && has { shot_modal.append(argv[i + 1]); i++; }
        else if a == "--shots" && has { each_split(argv[i + 1], ',') { shot_at.push(num(it)); }; i++; }
        else if a == "--demo" { demo = true; }
        else if a == "--keys" && has { keys_arg.append(argv[i + 1]); i++; }
        else if a == "--mouse" && has {
            // frame,x,y,d|u|m;...: the mouse moved, pressed or released at a frame.
            each_split(argv[i + 1], ';') {
                let p = split(it, ',');
                if p.len == 4 {
                    let kind = if p[3] == "d" { 1 } else if p[3] == "u" { 2 } else { 0 };
                    mouse_events.push([num(p[0]), num(p[1]), num(p[2]), kind]);
                }
            };
            i++;
        }
        else if a == "--no-save" { no_save = true; }
        else if a == "--keep-save" { keep_save = true; }
        else if a == "--back" && has { back_arg = num(argv[i + 1]); i++; }
        else if a == "--felt" && has { felt_arg = num(argv[i + 1]); i++; }
        else if a == "--size" && has {
            let p = split(argv[i + 1], 'x');
            if p.len == 2 { win_w = num(p[0]); win_h = num(p[1]); }
            i++;
        }
        i++;
    }
    if frames >= 0 && !keep_save { no_save = true; }

    find_save_dir();
    load_settings();
    if suits == 1 || suits == 2 || suits == 4 { settings.nsuits = suits; }
    if back_arg >= 0 { settings.back = clamp(back_arg, 0, 4); }
    if felt_arg >= 0 { settings.felt = clamp(felt_arg, 0, 4); }

    guard gfx::open("Spider Solitaire", win_w, win_h, gfx::WINDOW_RESIZABLE) else {
        write_stderr(str("gfx: ", gfx::error(), "\n"));
        return;
    }
    init_art();
    init_felt();
    init_sfx();
    init_hud();
    if frames >= 0 { gfx::inject_focus(true); }

    // The game left last time, or a new one.
    var g = Game { .. };
    var secs = 0.0;
    var was_counted = false;
    let size0 = gfx::screen_size();
    compute_layout(size0.x, size0.y, hud_height(size0.x, size0.y));
    if !seed_given && !no_save && load_game(g, secs, was_counted) {
        resume_game(g, secs, was_counted);
    } else {
        if !seed_given { seed = random_seed(); }
        start_game(settings.nsuits, seed);
    }
    if shot_modal.len > 0 { open_screen(shot_modal); }

    var drawn = 0;
    var last_w = 0.0;
    var last_h = 0.0;
    var demo_t = 1.2;
    var demo_filling = false;
    var backdrop = 0.0;
    while gfx::frame() {
        if drawn == frames { break; }
        each_split(keys_arg, ',') {
            let f, k, ok = split_once(it, ':');
            if ok {
                if num(f) == drawn { gfx::inject_key(k, true); }
                if num(f) + 1 == drawn { gfx::inject_key(k, false); }
            }
        };
        for e in mouse_events {
            if e[0] == drawn {
                gfx::inject_mouse(e[1], e[2], if e[3] == 0 { 0 } else { gfx::MOUSE_LEFT }, e[3] == 1);
            }
        }
        let dt = if frames >= 0 { 1.0 / 60.0 } else { min(gfx::delta_time(), 0.1) };
        now += dt;
        enabled = settings.sound;
        volume = settings.volume;

        let size = gfx::screen_size();
        let w = size.x as f64;
        let h = size.y as f64;
        compute_layout(w, h, hud_height(w, h));
        if w != last_w || h != last_h {
            if last_w > 0 { snap_all = true; }
            last_w = w;
            last_h = h;
        }
        ensure_atlas(lay.cw as i64, settings.back);
        ensure_felt(w as i64, h as i64, FELTS[settings.felt], lay.cw / 110);

        // Keys, unless a menu has them.
        let ui_open = any_screen_open();
        if !ui_open && !imgui::wants_keyboard() {
            let ctrl = gfx::key_down("Left Ctrl") || gfx::key_down("Right Ctrl");
            if (ctrl && gfx::key_pressed("Z")) || gfx::key_pressed("Backspace") { undo(); }
            if gfx::key_pressed("H") { show_hint(); }
            if gfx::key_pressed("D") { try_deal(); }
            if gfx::key_pressed("N") || gfx::key_pressed("F2") { open_screen("new"); }
        }
        if gfx::key_pressed("F11") { gfx::set_fullscreen(!gfx::fullscreen()); }
        if gfx::key_pressed("Escape") && !ui_open && gfx::fullscreen() { gfx::set_fullscreen(false); }

        // The clock runs while a game is being played.
        if counted && !finished && !ui_open && gfx::focused() { elapsed += dt; }

        // A recording plays itself: the best hint each beat, else a deal.
        if demo && !finished {
            demo_t -= dt;
            if demo_t <= 0 {
                demo_t = 0.3;
                let hs = useful_hints();
                if demo_filling && can_deal(game, settings.empty_deal) {
                    try_deal();
                    demo_filling = false;
                } else if hs.len > 0 && game.moves < 400 && !demo_filling {
                    let m = hs[0];
                    do_move(m.c, m.i, m.d);
                } else if can_deal(game, settings.empty_deal) {
                    try_deal();
                } else if useful_fills().len > 0 {
                    demo_filling = true;
                    let m = useful_fills()[0];
                    do_move(m.c, m.i, m.d);
                } else {
                    demo = false;
                }
            }
        }

        gfx2d::frame(gfx2d::rgb(0x0B1A12)) {
            let p = gfx::mouse_pos();
            handle_pointer(float2 { p.x, p.y }, !ui_open && !imgui::wants_pointer() && !demo);
            update_vis();
            update_particles(dt);
            // Behind a menu, the table blurs and dims.
            let want_blur = if ui_open { 1.0 } else { 0.0 };
            backdrop += (want_blur - backdrop) * min(dt * 10, 1.0);
            if backdrop < 0.01 { backdrop = 0; }
            fn scene() {
                draw_felt(w, h);
                draw_table(now);
                draw_cascade();
                draw_particles();
            }
            if backdrop > 0 {
                gfx2d::layer(gfx2d::LayerDesc { blur: (backdrop * 7) as f32 }) { scene(); };
            } else {
                scene();
            }
            if backdrop > 0 { gfx2d::rect(0, 0, w, h, gfx2d::rgba(0x000000, backdrop * 0.25)); }
            draw_hud(w, h, dt);
        };
        // The win's flying cards draw into their own texture, between frames.
        update_cascade(dt);

        drawn++;
        if drawn == frames && screenshot.len > 0 { gfx::screenshot(screenshot); }
        if screenshot.len > 0 && contains(shot_at, drawn) {
            let base = if ends_with(screenshot, ".png") { screenshot[..screenshot.len - 4] } else { screenshot[..] };
            gfx::screenshot(str(base, "_", drawn, ".png"));
        }
    }
    if !finished && !no_save { save_game(game, elapsed, counted); }
    save_settings();
    audio::close();
    gfx::close();
}
