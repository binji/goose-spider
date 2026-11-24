// The table: where every card goes, how it gets there, what the mouse does
// to them, and drawing it all.
import std;
import math;
import vec;
import gfx;
import .rules;
import .art;
import .sfx;
import .store;

// --- the game, and its history ------------------------------------------------

var game = Game { .. };
var undo_stack: Game[>..<] = [];
var elapsed = 0.0;            // seconds of play
var counted = false;          // a move made, so it counts in the statistics
var finished = false;         // won, and recorded
var won_at = 0.0;             // when it was won, on the animation clock
var now = 0.0;                // the animation clock
var message: u8[>..] = [];    // a note for the HUD to show, taken by it

// --- layout ---------------------------------------------------------------------

struct Layout {
    w: f64 = 0.0, h: f64 = 0.0,
    top: f64 = 0.0,           // below the HUD
    cw: f64 = 0.0, ch: f64 = 0.0,
    gap: f64 = 0.0,
    x0: f64 = 0.0, y0: f64 = 0.0,
    ybot: f64 = 0.0,          // the tableau's cards end above this
    strip_y: f64 = 0.0,       // the stock and foundations
    small: f64 = 0.8,         // their scale
    found_x: f64 = 0.0, found_dx: f64 = 0.0,
    stock_x: f64 = 0.0, stock_dx: f64 = 0.0,
    right: f64 = 0.0,
}
var lay = Layout { .. };

fn compute_layout(w: f64, h: f64, top: f64) {
    let m = max(10.0, w * 0.012);
    let cw_w = (w - 2 * m) / (10 + 9 * 0.14);
    let cw_h = (h - top - 2 * m) / (CARD_ASPECT * 4.4);
    let cw = floor(max(min(cw_w, cw_h), 24.0));
    let ch = floor(cw * CARD_ASPECT);
    let gap = min((w - 2 * m - 10 * cw) / 9, cw * 0.5);
    let span = 10 * cw + 9 * gap;
    let x0 = floor((w - span) / 2);
    let small = 0.8;
    lay = Layout { w: w, h: h, top: top, cw: cw, ch: ch, gap: gap, x0: x0, y0: top + m * 0.8,
                   small: small, right: x0 + span, .. };
    lay.strip_y = h - m - ch * small;
    lay.ybot = lay.strip_y - m * 0.6;
    lay.found_x = x0;
    lay.found_dx = cw * small * 0.24;
    lay.stock_dx = cw * small * 0.2;
    lay.stock_x = lay.right - cw * small;
}

fn col_x(c: i64) -> f64 { lay.x0 + c * (lay.cw + lay.gap) }

// The spacing in column c after a face-down card and after a face-up one:
// squeezed, the face-down ones first, when the column is too long to fit.
fn column_offsets(c: i64) -> f64, f64 {
    let col = game.cols[c];
    let fd = lay.ch * 0.11;
    let fu = lay.ch * 0.26;
    var down = 0;
    var up = 0;
    for i in col.len - 1 {
        if game.up[col[i]] { up++; } else { down++; }
    }
    let total = down * fd + up * fu;
    let avail = lay.ybot - lay.ch - lay.y0;
    if total > avail && total > 0 {
        // Squeeze the face-down cards first, then everything evenly.
        let fd_min = lay.ch * 0.045;
        let save = down * (fd - fd_min);
        if total - save <= avail {
            let f = (avail - up * fu) / max(down * fd, 1.0);
            return fd * f, fu;
        }
        let f = avail / (down * fd_min + up * fu);
        return fd_min * f, fu * f;
    }
    return fd, fu;
}

fn card_y(c: i64, i: i64) -> f64 {
    let fd, fu = column_offsets(c);
    var y = lay.y0;
    for k in i { y += if game.up[game.cols[c][k]] { fu } else { fd }; }
    y
}

fn stock_pos(i: i64) -> float2 {
    let groups = (game.stock.len + 9) / 10;
    let g = i / 10;
    v2(lay.stock_x - (groups - 1 - g) * lay.stock_dx, lay.strip_y)
}
fn found_pos(pile: i64) -> float2 { v2(lay.found_x + pile * lay.found_dx, lay.strip_y) }

fn v2(x: f64, y: f64) -> float2 { float2 { x as f32, y as f32 } }

// --- each card's motion ------------------------------------------------------------

struct Vis {
    x: f64 = 0.0, y: f64 = 0.0, s: f64 = 1.0,         // where it's drawn now
    fx: f64 = 0.0, fy: f64 = 0.0, fs: f64 = 1.0,      // the move's start
    tx: f64 = -1.0e9, ty: f64 = 0.0, ts: f64 = 1.0,   // and its end
    t0: f64 = 0.0, dur: f64 = 0.0,
    face: f64 = 0.0, ff: f64 = 0.0, ft: f64 = 0.0, f0: f64 = 0.0, fdur: f64 = 0.2,
    delay: f64 = 0.0,                                 // for the next move
    flip_delay: f64 = 0.0,
    shake: f64 = -10.0,                               // when it was refused
    lift: f64 = 0.0,
    hidden: bool = false,                             // flying in the win's cascade
    zkey: f64 = 0.0,                                  // its place in the drawing order when last still
    via_on: bool = false,                             // go by (vx, vy) on the next move,
    vx: f64 = 0.0, vy: f64 = 0.0,
    via_leg: bool = false,                            // on the way there now,
    depart: f64 = 0.0,                                // and leave it for the target no sooner than this
}
var vis: Vis[104] = [Vis { .. }; 104];
var snap_all = true;

fn speed() -> f64 { 1.0 / max(settings.speed, 0.1) }

fn ease_out(p: f64) -> f64 { 1 - (1 - p) * (1 - p) * (1 - p) }
fn smooth(p: f64) -> f64 { p * p * (3 - 2 * p) }

fn moving(v: Vis) -> bool { now < v.t0 + v.dur }

fn update_vis() {
    // Where each card is in the game, computed once a frame.
    var tpos: float2[104] = [float2_0; 104];
    var tscale: f64[104] = [1.0; 104];
    var tup: bool[104] = [false; 104];
    for c in NCOLS {
        let col = game.cols[c];
        let fd, fu = column_offsets(c);
        var y = lay.y0;
        for i in col.len {
            let id = col[i];
            tpos[id] = v2(col_x(c), y);
            tup[id] = game.up[id];
            y += if game.up[id] { fu } else { fd };
        }
    }
    for i in game.stock.len { let id = game.stock[i]; tpos[id] = stock_pos(i); tscale[id] = lay.small; }
    for i in game.found.len { let id = game.found[i]; tpos[id] = found_pos(i / 13); tscale[id] = lay.small; tup[id] = true; }

    for id in NCARDS {
        let v .= vis[id];
        let t = tpos[id];
        if is_dragged(id) {
            let k = id_index_in_drag(id);
            v.x = drag_pos.x;
            v.y = drag_pos.y + k * drag_fan;
            v.fx = v.x; v.fy = v.y; v.tx = v.x; v.ty = v.y;
            v.s = 1.0; v.fs = 1.0; v.ts = 1.0;
            v.t0 = -10; v.dur = 0;
            v.lift = min(v.lift + 0.15, 1.0);
        } else if v.via_leg && !snap_all {
            // The first leg done, the card sets off for where it belongs.
            if now >= v.t0 + v.dur {
                v.via_leg = false;
                v.fx = v.x; v.fy = v.y; v.fs = v.s;
                v.tx = t.x; v.ty = t.y; v.ts = tscale[id];
                let dist = length(float2 { (t.x - v.x) as f32, (t.y - v.y) as f32 });
                v.t0 = max(now, v.depart);
                v.dur = (0.16 + 0.3 * sqrt(min(dist / max(lay.w, 1.0), 1.5))) * speed();
            }
        } else if v.via_on && !snap_all {
            // First to the waypoint, at once.
            v.via_on = false;
            v.via_leg = true;
            v.fx = v.x; v.fy = v.y; v.fs = v.s;
            v.tx = v.vx; v.ty = v.vy; v.ts = 1.0;
            let dist = length(float2 { (v.vx - v.x) as f32, (v.vy - v.y) as f32 });
            v.t0 = now;
            v.dur = (0.16 + 0.3 * sqrt(min(dist / max(lay.w, 1.0), 1.5))) * speed();
            v.delay = 0;
        } else if abs(t.x - v.tx) > 0.5 || abs(t.y - v.ty) > 0.5 || abs(tscale[id] - v.ts) > 0.001 {
            v.via_on = false;
            v.via_leg = false;
            if snap_all {
                v.x = t.x; v.y = t.y; v.s = tscale[id];
                v.t0 = -10; v.dur = 0;
            } else {
                let dist = length(float2 { (t.x - v.x) as f32, (t.y - v.y) as f32 });
                v.t0 = now + v.delay;
                v.dur = (0.16 + 0.3 * sqrt(min(dist / max(lay.w, 1.0), 1.5))) * speed();
            }
            v.fx = v.x; v.fy = v.y; v.fs = v.s;
            v.tx = t.x; v.ty = t.y; v.ts = tscale[id];
            v.delay = 0;
        }
        if !is_dragged(id) {
            let p = if v.dur <= 0 { 1.0 } else { clamp((now - v.t0) / v.dur, 0.0, 1.0) };
            let e = ease_out(p);
            v.x = v.fx + (v.tx - v.fx) * e;
            v.y = v.fy + (v.ty - v.fy) * e;
            v.s = v.fs + (v.ts - v.fs) * e;
            let arc = if p > 0 && p < 1 { sin(p * PI) } else { 0.0 };
            v.lift = max(arc, v.lift - 0.08);
        }
        // Turning over.
        let want = if tup[id] { 1.0 } else { 0.0 };
        if want != v.ft {
            if snap_all {
                v.face = want; v.ff = want; v.f0 = -10;
            } else {
                v.ff = v.face;
                let start = if moving(v) { v.t0 + v.dur * 0.45 } else { now };
                v.f0 = start + v.flip_delay;
                v.fdur = 0.24 * speed();
            }
            v.ft = want;
            v.flip_delay = 0;
        }
        let fp = clamp((now - v.f0) / max(v.fdur, 0.001), 0.0, 1.0);
        v.face = v.ff + (v.ft - v.ff) * smooth(fp);
    }
    snap_all = false;
}

// --- dragging --------------------------------------------------------------------------

var drag_on = false;          // the cards follow the pointer
var drag_pending = false;     // pressed on a run, not yet moved far
var drag_col = -1;
var drag_idx = -1;
var drag_grab = float2_0;     // the pointer from the run's first card
var drag_start = float2_0;
var drag_pos = float2_0;      // the run's first card
var drag_fan = 0.0;

fn is_dragged(id: i64) -> bool {
    if !drag_on || drag_col < 0 { return false; }
    let col = game.cols[drag_col];
    for i in drag_idx..col.len { if col[i] == id { return true; } }
    false
}
fn id_index_in_drag(id: i64) -> i64 {
    let col = game.cols[drag_col];
    for i in drag_idx..col.len { if col[i] == id { return i - drag_idx; } }
    0
}

// The card under the pointer: its column and index, the topmost first.
fn hit_card(p: float2) -> i64, i64 {
    for c in NCOLS {
        let col = game.cols[c];
        var i = col.len - 1;
        while i >= 0 {
            let v = vis[col[i]];
            if p.x >= v.x && p.x < v.x + lay.cw && p.y >= v.y && p.y < v.y + lay.ch { return c, i; }
            i--;
        }
    }
    return -1, -1;
}
fn hit_stock(p: float2) -> bool {
    if game.stock.len == 0 { return false; }
    let groups = (game.stock.len + 9) / 10;
    let x = lay.stock_x - (groups - 1) * lay.stock_dx;
    p.x >= x && p.x < lay.stock_x + lay.cw * lay.small && p.y >= lay.strip_y && p.y < lay.strip_y + lay.ch * lay.small
}
fn hit_column_slot(p: float2) -> i64 {
    for c in NCOLS {
        let x = col_x(c);
        if p.x >= x && p.x < x + lay.cw && p.y >= lay.y0 && p.y < lay.ybot { return c; }
    }
    -1
}

// Where the carried run would go: the column it most overlaps that takes it.
fn drop_target() -> i64 {
    var best = -1;
    var best_area = 0.0;
    let x0 = drag_pos.x as f64;
    let y0 = drag_pos.y as f64;
    let x1 = x0 + lay.cw;
    let y1 = y0 + lay.ch;
    for d in NCOLS {
        if !can_drop(game, drag_col, drag_idx, d) { continue; }
        let cx = col_x(d);
        let n = game.cols[d].len;
        let top = lay.y0;
        let bottom = if n == 0 { lay.y0 + lay.ch } else { card_y(d, n - 1) + lay.ch };
        let ox = min(x1, cx + lay.cw) - max(x0, cx);
        let oy = min(y1, bottom) - max(y0, top);
        if ox <= 0 || oy <= 0 { continue; }
        let area = ox * oy;
        if area > best_area { best = d; best_area = area; }
    }
    best
}

fn cancel_drag() {
    drag_on = false;
    drag_pending = false;
    drag_col = -1;
}

// --- actions ---------------------------------------------------------------------------

struct Burst { at: f64, pos: float2, kind: i64, hue: f64 }
var bursts: Burst[>..<] = [];

fn push_undo() { undo_stack.push(game); }

// Finished runs leave the table: each card first goes where the move or
// deal put it, then they fly home one by one, the ace first, with a
// sparkle where they land.
fn finish_runs(out: Outcome&) {
    let mid = game;
    let before = out.completed;
    complete_all(game, out);
    guard out.completed > before;
    // Where each card lay before the runs left.
    let after = game;
    game = mid;
    var pos: float2[104] = [float2_0; 104];
    for c in NCOLS {
        for i in game.cols[c].len { pos[game.cols[c][i]] = v2(col_x(c), card_y(c, i)); }
    }
    game = after;
    let runs = out.completed - before;
    let n = game.found.len;
    let gap = 0.05 * speed();
    let wait = 0.32 * speed();
    for r in runs {
        let start = n - 13 * (runs - r);
        for j in 13 {
            let id = game.found[start + j];
            let v .= vis[id];
            v.via_on = true;
            v.vx = pos[id].x;
            v.vy = pos[id].y;
            v.depart = now + wait + (j + r * 14) * gap;
        }
        let p = found_pos(start / 13);
        bursts.push(Burst { now + wait + (13 + r * 14) * gap + 0.35 * speed(),
                            v2(p.x + lay.cw * lay.small / 2, p.y + lay.ch * lay.small / 2), 0, 0.12 });
        chimes.push(now + wait + (13 + r * 14) * gap + 0.2 * speed());
    }
    // The card under a run turns over once the run has gone.
    if out.completed_col >= 0 {
        let t = top_of(game, out.completed_col);
        if t >= 0 && game.up[t] { vis[t].flip_delay = wait + 13 * gap; }
    }
}
var chimes: f64[>..<] = [];

fn after_action(out: Outcome) {
    if won(game) && !finished {
        finished = true;
        won_at = now + (0.32 + 14 * 0.05) * speed() + 0.5;
        record_result(game.nsuits, true, game.score, elapsed, game.moves);
        clear_saved_game();
    } else {
        save_game(game, elapsed, counted);
        if game.stock.len == 0 && hints(game).len == 0 {
            message.clear();
            message.append("No moves left. Undo a few moves, or start a new game.");
        }
    }
}

var last_move_id = -1;         // the first card of the last move, and where it came from
var last_move_from = -1;

// The hints, less those that lead back to a position already seen.
fn useful_hints() -> Move[>..] { not_seen(hints(game)) }
fn useful_fills() -> Move[>..] { not_seen(fill_moves(game)) }

fn not_seen(hs: Move[:]) -> Move[>..] {
    var seen: u64[>..] = [];
    for g in undo_stack { seen.push(position_hash(g)); }
    seen.push(position_hash(game));
    var out: Move[>..] = [];
    // An empty column must be filled before a deal: emptying another undoes that.
    let filling = game.stock.len > 0 && !settings.empty_deal && empty_columns(game) > 0;
    for m in hs {
        if filling && m.i == 0 && game.cols[m.d].len > 0 { continue; }
        if game.cols[m.c][m.i] == last_move_id && m.d == last_move_from { continue; }
        if contains(seen, position_hash(after_move(game, m))) { continue; }
        out.push(m);
    }
    out
}

fn do_move(c: i64, i: i64, d: i64) {
    last_move_id = game.cols[c][i];
    last_move_from = c;
    push_undo();
    counted = true;
    let n = game.cols[c].len;
    // A card left face down turns over as the run lands.
    let had_reveal = i > 0 && !game.up[game.cols[c][i - 1]];
    var out = move_run(game, c, i, d);
    finish_runs(out);
    if had_reveal && game.cols[c].len > 0 {
        vis[top_of(game, c)].flip_delay = 0.12 * speed();
        play(snd_flip, 0.6, 1.0, pan_of(c));
    }
    play_varied(snd_place, 1.0, pan_of(d));
    hint_until = 0;
    after_action(out);
}

fn pan_of(c: i64) -> f64 { (c - 4.5) / 9 }

fn try_deal() -> bool {
    if game.stock.len == 0 || finished { return false; }
    cancel_drag();
    if !can_deal(game, settings.empty_deal) {
        play(snd_nope);
        message.clear();
        message.append("Fill the empty columns before dealing.");
        for c in NCOLS { if game.cols[c].len == 0 { empty_flash = now; } }
        return false;
    }
    push_undo();
    counted = true;
    // Ten cards fly out one after another, turning over as they go.
    let n = game.stock.len;
    for k in min(10, n) {
        let id = game.stock[n - 1 - k];
        vis[id].delay = k * 0.055 * speed();
        deal_ticks.push(now + k * 0.055 * speed() + 0.05);
    }
    var out = deal(game);
    finish_runs(out);
    hint_until = 0;
    after_action(out);
    true
}
var deal_ticks: f64[>..<] = [];
var empty_flash = -10.0;

fn undo() {
    if undo_stack.len == 0 || finished { play(snd_nope, 0.6); return; }
    cancel_drag();
    last_move_id = -1;
    let prev = undo_stack.pop();
    let score = game.score;
    let moves = game.moves;
    game = prev;
    game.score = min(prev.score, score) - 1;
    game.moves = moves + 1;
    hint_until = 0;
    play(snd_deal, 0.8, 0.8);
    save_game(game, elapsed, counted);
}

fn start_game(nsuits: i64, seed: u64) {
    if counted && !finished {
        record_result(game.nsuits, false, game.score, elapsed, game.moves);
    }
    game = new_game(nsuits, seed);
    undo_stack.resize(0);
    elapsed = 0;
    counted = false;
    finished = false;
    hint_until = 0;
    last_move_id = -1;
    bursts.resize(0);
    chimes.resize(0);
    particles.resize(0);
    cascade_reset();
    cancel_drag();
    // Everything starts in the stock's place, and is dealt out from it.
    let sp = v2(lay.stock_x, lay.strip_y);
    var order = 0;
    for id in NCARDS {
        let v .= vis[id];
        v.x = sp.x; v.y = sp.y; v.s = lay.small;
        v.fx = v.x; v.fy = v.y; v.fs = v.s;
        v.tx = v.x; v.ty = v.y; v.ts = v.s;
        v.t0 = -10; v.dur = 0;
        v.face = 0; v.ff = 0; v.ft = 0;
        v.hidden = false;
        v.lift = 0;
    }
    for row in 6 {
        for c in NCOLS {
            if row >= game.cols[c].len { continue; }
            let id = game.cols[c][row];
            vis[id].delay = order * 0.028 * speed() + 0.15;
            deal_ticks.push(now + order * 0.028 * speed() + 0.2);
            order++;
        }
    }
    save_game(game, elapsed, counted);
    save_settings();
}

fn resume_game(g: Game, secs: f64, was_counted: bool) {
    game = g;
    elapsed = secs;
    counted = was_counted;
    finished = false;
    undo_stack.resize(0);
    snap_all = true;
}

// --- hints -------------------------------------------------------------------------------

var hint_until = 0.0;
var hint_move = Move { -1, -1, -1, 0 };
var hint_stock = false;
var hint_index = 0;
var last_hint_moves = -1;

fn show_hint() {
    let hs = useful_hints();
    if game.moves != last_hint_moves { hint_index = 0; }
    last_hint_moves = game.moves;
    hint_stock = false;
    if hs.len > 0 {
        hint_move = hs[hint_index % hs.len];
        hint_index++;
        hint_until = now + 2.4;
        play(snd_hint, 0.8);
    } else if game.stock.len > 0 && !can_deal(game, settings.empty_deal) && useful_fills().len > 0 {
        hint_move = useful_fills()[0];
        hint_until = now + 2.4;
        play(snd_hint, 0.8);
        message.clear();
        message.append("Fill the empty column, then deal a new row.");
    } else if game.stock.len > 0 {
        hint_stock = true;
        hint_move = Move { -1, -1, -1, 0 };
        hint_until = now + 2.4;
        play(snd_hint, 0.8);
        message.clear();
        message.append("No moves on the table: deal a new row.");
    } else {
        play(snd_nope);
        message.clear();
        message.append("No moves left. Try Undo, or start a new game.");
    }
}

// --- input -----------------------------------------------------------------------------------

var hover_col = -1;
var hover_idx = -1;

fn handle_pointer(p: float2, enabled: bool) {
    hover_col = -1;
    hover_idx = -1;
    if !enabled || finished {
        if drag_on || drag_pending { cancel_drag(); }
        return;
    }
    let c, i = hit_card(p);
    if c >= 0 && can_pick(game, c, i) { hover_col = c; hover_idx = i; }

    if gfx::mouse_pressed(gfx::MOUSE_LEFT) {
        if hit_stock(p) {
            try_deal();
        } else if c >= 0 {
            if can_pick(game, c, i) {
                drag_pending = true;
                drag_col = c;
                drag_idx = i;
                let v = vis[game.cols[c][i]];
                drag_grab = float2 { (p.x - v.x) as f32, (p.y - v.y) as f32 };
                drag_start = p;
                drag_pos = v2(v.x, v.y);
                let fd, fu = column_offsets(c);
                drag_fan = fu;
            } else {
                // Not a run that can be picked up: it shakes its head.
                let col = game.cols[c];
                for k in i..col.len { vis[col[k]].shake = now; }
                play(snd_nope, 0.5);
            }
        }
    }
    if drag_pending && gfx::mouse_down(gfx::MOUSE_LEFT) {
        if length(p - drag_start) > 6 {
            drag_pending = false;
            drag_on = true;
            play(snd_flip, 0.5, 0.9);
        }
    }
    if drag_on {
        drag_pos = p - drag_grab;
        if !gfx::mouse_down(gfx::MOUSE_LEFT) {
            let d = drop_target();
            let c0 = drag_col;
            let i0 = drag_idx;
            drag_on = false;
            drag_col = -1;
            if d >= 0 {
                do_move(c0, i0, d);
            } else {
                play(snd_deal, 0.7, 0.8);
            }
        }
    } else if drag_pending && !gfx::mouse_down(gfx::MOUSE_LEFT) {
        // A click: the run goes where it fits best.
        drag_pending = false;
        let c0 = drag_col;
        let i0 = drag_idx;
        drag_col = -1;
        let d = best_drop(game, c0, i0);
        if d >= 0 {
            do_move(c0, i0, d);
        } else {
            let col = game.cols[c0];
            for k in i0..col.len { vis[col[k]].shake = now; }
            play(snd_nope, 0.6);
        }
    }
    let hc, hi = hit_card(p);
    if hc >= 0 && can_pick(game, hc, hi) { hover_col = hc; hover_idx = hi; } else { hover_col = -1; }
    let want = if drag_on { gfx::CURSOR_MOVE } else if hover_col >= 0 || hit_stock(p) { gfx::CURSOR_POINTER }
               else { gfx::CURSOR_DEFAULT };
    set_cursor(want);
}

var cursor_now = -1;
fn set_cursor(c: i64) {
    if c != cursor_now { cursor_now = c; gfx::set_cursor(c); }
}

// --- particles ----------------------------------------------------------------------------------

struct Particle {
    pos: float2, vel: float2,
    life: f64, max_life: f64,
    size: f64,
    color: gfx2d::Color,
    kind: i64,                // 0 a sparkle, 1 a firework's spark, 2 confetti
    angle: f64 = 0.0, spin: f64 = 0.0,
    drag: f64 = 0.0,
}
var particles: Particle[>..<] = [];
var prand = rng { 0x5151 };
fn pr() -> f64 { rand_flt(prand) }
fn pr(lo: f64, hi: f64) -> f64 { lo + (hi - lo) * rand_flt(prand) }

fn spawn_burst(b: Burst) {
    let scale = lay.cw / 110;
    if b.kind == 0 {
        // A finished run: gold sparkles, and a ring.
        for i in 40 {
            let a = pr(0, TAU);
            let sp = pr(60, 340) * scale;
            particles.push(Particle { pos: b.pos, vel: v2(cos(a) * sp, sin(a) * sp - 120 * scale), life: pr(0.6, 1.2),
                                      max_life: 1.2, size: pr(2.0, 4.5) * scale,
                                      color: gfx2d::oklch(pr(0.82, 0.95), pr(0.08, 0.16), pr(70, 100)), kind: 0,
                                      angle: pr(0, TAU), spin: pr(-6, 6), drag: 1.5 });
        }
    } else {
        // A firework: a sphere of sparks in one hue, a few white.
        let n = 70;
        let hue = b.hue * 360;
        let sp0 = pr(260, 420) * scale;
        for i in n {
            let a = i * TAU / n + pr(-0.05, 0.05);
            let sp = sp0 * (if pr() < 0.6 { pr(0.85, 1.0) } else { pr(0.3, 0.85) });
            let white = pr() < 0.15;
            particles.push(Particle { pos: b.pos, vel: v2(cos(a) * sp, sin(a) * sp), life: pr(1.1, 1.7),
                                      max_life: 1.7, size: pr(1.6, 3.0) * scale,
                                      color: if white { gfx2d::rgb(0xFFFFFF) } else { gfx2d::oklch(0.78, 0.19, hue + pr(-15, 15)) },
                                      kind: 1, drag: 1.2 });
        }
        play(snd_flip, 0.5, 0.5, (b.pos.x / max(lay.w, 1.0)) * 2 - 1);
    }
}

fn spawn_confetti() {
    let scale = lay.cw / 110;
    for i in 160 {
        particles.push(Particle { pos: v2(pr(0, lay.w), pr(-lay.h * 0.6, -10)), vel: v2(pr(-40, 40), pr(60, 160)),
                                  life: 7.0, max_life: 7.0, size: pr(5, 9) * scale,
                                  color: gfx2d::oklch(0.75, 0.17, pr(0, 360)), kind: 2,
                                  angle: pr(0, TAU), spin: pr(-8, 8) });
    }
}

fn update_particles(dt: f64) {
    var i = 0;
    while i < bursts.len {
        if now >= bursts[i].at {
            spawn_burst(bursts[i]);
            bursts[i] = bursts[bursts.len - 1];
            bursts.pop();
        } else {
            i++;
        }
    }
    var q = 0;
    while q < chimes.len {
        if now >= chimes[q] {
            play(snd_chime, 0.9);
            chimes[q] = chimes[chimes.len - 1];
            chimes.pop();
        } else {
            q++;
        }
    }
    var k = 0;
    while k < deal_ticks.len {
        if now >= deal_ticks[k] {
            play_varied(snd_deal, 0.8);
            deal_ticks[k] = deal_ticks[deal_ticks.len - 1];
            deal_ticks.pop();
        } else {
            k++;
        }
    }
    let g = (if lay.cw > 0 { lay.cw / 110 } else { 1.0 }) as f32;
    for &p in particles {
        p.life -= dt;
        let damp = exp(-p.drag * dt) as f32;
        p.vel = p.vel * damp;
        let grav = match p.kind { 0 => 260.0, 1 => 150.0, _ => 40.0 };
        p.vel.y += (grav * dt) as f32 * g;
        if p.kind == 2 {
            p.vel.x += (sin(now * 2 + p.angle * 3) * 30 * dt) as f32;
        }
        p.pos = p.pos + p.vel * (dt as f32);
        p.angle += p.spin * dt;
    }
    var w = 0;
    for i2 in particles.len {
        let p = particles[i2];
        if p.life > 0 && p.pos.y < lay.h + 40 { particles[w] = p; w++; }
    }
    particles.resize(w);
}

// --- the win: fireworks, and the cards cascading off the foundations ---------------------------

struct Flyer { id: i64, pos: float2, vel: float2 }
var cascade_tex = gfx::Texture { 0 };
var cascade_w = 0;
var cascade_h = 0;
var cascade_on = false;
var cascade_clear = false;
var cascade_next = 0;          // cards launched so far
var cascade_t = 0.0;           // when the next goes
var flyers: Flyer[>..<] = [];
var fireworks_next = 0.0;
var fireworks_left = 0;

fn cascade_reset() {
    cascade_on = false;
    cascade_next = 0;
    flyers.resize(0);
    cascade_clear = true;
    fireworks_left = 0;
    for id in NCARDS { vis[id].hidden = false; }
}

fn start_celebration() {
    cascade_on = true;
    cascade_clear = true;
    cascade_next = 0;
    cascade_t = now + 0.3;
    fireworks_left = 14;
    fireworks_next = now;
    spawn_confetti();
    play(snd_win, 1.0);
}

// Out of a gfx2d frame: the flying cards drawn into the trail texture,
// which is never cleared while they fly.
fn update_cascade(dt: f64) {
    if !finished { return; }
    if !cascade_on && now >= won_at { start_celebration(); }
    guard cascade_on;
    if now >= fireworks_next {
        // A quick volley, then one now and then for as long as the table is won.
        fireworks_left--;
        fireworks_next = now + (if fireworks_left > 0 { pr(0.25, 0.55) } else { pr(0.9, 2.2) });
        bursts.push(Burst { now, v2(pr(lay.w * 0.12, lay.w * 0.88), pr(lay.h * 0.12, lay.h * 0.45)), 1, pr() });
    }
    let w = lay.w as i64;
    let h = lay.h as i64;
    if cascade_tex.id == 0 || cascade_w != w || cascade_h != h {
        if cascade_tex.id != 0 { gfx::release(cascade_tex); }
        cascade_tex = gfx::render_target(w, h, gfx::RGBA8);
        cascade_w = w;
        cascade_h = h;
        cascade_clear = true;
    }
    if cascade_clear {
        gfx2d::draw_into(cascade_tex, gfx2d::TRANSPARENT) {};
        cascade_clear = false;
    }
    // One card at a time leaves the top of a pile, from the last pile back.
    let scale = lay.cw / 110;
    if flyers.len < 3 && now >= cascade_t && cascade_next < game.found.len {
        let n = game.found.len;
        // The top of each pile in turn: pile p's top is found[13p + 12 - depth].
        let piles = n / 13;
        let depth = cascade_next / piles;
        let pile = piles - 1 - cascade_next % piles;
        let id = game.found[pile * 13 + 12 - depth];
        let v .= vis[id];
        v.hidden = true;
        let dir = if pr() < 0.5 { -1.0 } else { 1.0 };
        flyers.push(Flyer { id, v2(v.x, v.y), v2(dir * pr(140, 380) * scale, -pr(900, 1350) * scale) });
        cascade_next++;
        cascade_t = now + 0.18;
    }
    guard flyers.len > 0 || cascade_next > 0;
    let cw = lay.cw * lay.small;
    let ch = lay.ch * lay.small;
    gfx2d::begin(cascade_tex);
    // The trail fades as it ages.
    gfx2d::layer(gfx2d::LayerDesc { blend: gfx2d::BLEND_ERASE }) {
        gfx2d::rect(0, 0, lay.w, lay.h, gfx2d::rgba(0x000000, 0.035));
    };
    // Small steps, so the trail is unbroken.
    let steps = 3;
    for s in steps {
        let h1 = dt / steps;
        for &f in flyers {
            f.vel.y += (1600 * scale * h1) as f32;
            f.pos = f.pos + f.vel * (h1 as f32);
            if f.pos.y + ch > lay.h {
                f.pos.y = (lay.h - ch) as f32;
                f.vel.y = -abs(f.vel.y) * 0.8;
                if abs(f.vel.y) > 300 * scale { play_varied(snd_place, 0.18, (f.pos.x / max(lay.w, 1.0)) * 2 - 1); }
            }
            draw_card_at(f.id, f.pos.x, f.pos.y, cw, ch, 1.0, 1.0);
        }
    }
    gfx2d::end();
    var k = 0;
    for i in flyers.len {
        let f = flyers[i];
        if f.pos.x > -cw && f.pos.x < lay.w { flyers[k] = f; k++; }
    }
    flyers.resize(k);
}

// --- drawing ----------------------------------------------------------------------------------------

fn card_src(id: i64, face: bool) -> gfx2d::Rect {
    if face { face_src(rank_of(id), suit_of(game, id)) } else { back_src() }
}

// A card's picture at (x, y), w by h, turned `face` of the way over
// (0 its back, 1 its face).
fn draw_card_at(id: i64, x: f64, y: f64, w: f64, h: f64, face: f64, alpha: f64) {
    let a = face * PI;
    let sx = abs(cos(a));
    let front = face >= 0.5;
    let bump = 1 + 0.06 * sin(a);
    let dw = w * sx * bump;
    let dh = h * bump;
    let dx = x + (w - dw) / 2;
    let dy = y + (h - dh) / 2;
    if dw < 0.5 { return; }
    gfx2d::image(atlas, gfx2d::rect_of(dx, dy, dw, dh), card_src(id, front), gfx2d::with_alpha(gfx2d::WHITE, alpha));
}

fn shake_offset(v: Vis) -> f64 {
    let t = now - v.shake;
    if t < 0 || t > 0.4 { 0.0 } else { sin(t * 55) * 6 * (1 - t / 0.4) * lay.cw / 110 }
}

struct Order { key: f64, id: i64 }

var hover_amt = 0.0;
var hover_run_col = -1;
var hover_run_idx = 0;

fn in_run(id: i64, c: i64, i: i64) -> bool {
    if c < 0 { return false; }
    let col = game.cols[c];
    for k in i..col.len { if col[k] == id { return true; } }
    false
}

fn draw_slot(x: f64, y: f64, w: f64, h: f64, label: const u8[:], glow: f64) {
    let r = w * 0.07;
    gfx2d::rounded_rect(x, y, w, h, r, gfx2d::rgba(0x000000, 0.12 + glow * 0.1));
    gfx2d::rounded_rect_outline(x + 1, y + 1, w - 2, h - 2, r, 1.5 + glow, gfx2d::rgba(0xFFFFFF, 0.16 + glow * 0.5));
    if label.len > 0 {
        gfx2d::text(x + w / 2, y + h / 2, label,
                    gfx2d::TextStyle { font: sans, size: w * 0.16, align: gfx2d::ALIGN_CENTER, baseline: gfx2d::BASELINE_MIDDLE },
                    gfx2d::rgba(0xFFFFFF, 0.18 + glow * 0.3));
    }
}

fn draw_table(t: f64) {
    let cw = lay.cw;
    let ch = lay.ch;
    // Empty places: the columns', the foundations', the stock's.
    let flash = max(0.0, 1 - (now - empty_flash) / 0.8);
    for c in NCOLS {
        if game.cols[c].len == 0 {
            draw_slot(col_x(c), lay.y0, cw, ch, "", flash * (0.5 + 0.5 * sin(now * 20)));
        }
    }
    let sw = cw * lay.small;
    let sh = ch * lay.small;
    // The foundations' tray, and an outline where the next finished run goes.
    let tray_w = sw + (NSETS - 1) * lay.found_dx;
    gfx2d::rounded_rect(lay.found_x - 6, lay.strip_y - 6, tray_w + 12, sh + 12, sw * 0.1, gfx2d::rgba(0x000000, 0.12));
    let next = game.found.len / 13;
    if next < NSETS {
        let fp = found_pos(next);
        draw_slot(fp.x, fp.y, sw, sh, if next == 0 { "K-A" } else { "" }, 0);
    }
    if game.stock.len == 0 {
        draw_slot(lay.stock_x, lay.strip_y, sw, sh, "", 0);
    }

    // The cards, in order: still ones by their place, moving ones over them
    // by when they set out, carried ones over all.
    var order: Order[>..<] = [];
    for i in game.stock.len { let id = game.stock[i]; order.push(Order { i * 0.01, id }); }
    for i in game.found.len { let id = game.found[i]; order.push(Order { 10 + i * 0.01, id }); }
    for c in NCOLS {
        let col = game.cols[c];
        for i in col.len { order.push(Order { 100 + c * 200 + i, col[i] }); }
    }
    for &o in order {
        let v .= vis[o.id];
        if is_dragged(o.id) {
            o.key = 1.0e9 + id_index_in_drag(o.id);
        } else if now < v.t0 {
            o.key = v.zkey;            // waiting to go: stays where it lies
        } else if moving(v) {
            o.key = 1.0e5 + (v.t0 + 100) * 100 + o.key * 0.0001;
        } else {
            v.zkey = o.key;
        }
    }
    sort(order) { a, b => a.key < b.key };

    let target = if drag_on { drop_target() } else { -1 };
    let hint_on = now < hint_until;
    let pulse = 0.5 + 0.5 * sin(now * 7);

    // The run under the pointer rises a little, to say it can be picked up.
    let hovering = hover_col >= 0 && hover_idx < game.cols[hover_col].len && !drag_on && !drag_pending;
    hover_amt += ((if hovering { 1.0 } else { 0.0 }) - hover_amt) * 0.25;
    if hovering { hover_run_col = hover_col; hover_run_idx = hover_idx; }
    for o in order {
        let v = vis[o.id];
        if v.hidden { continue; }
        let w = cw * v.s;
        let h = ch * v.s;
        let x = v.x + shake_offset(v);
        var y = v.y;
        var lift = v.lift;
        if hover_amt > 0.01 && in_run(o.id, hover_run_col, hover_run_idx) {
            lift = max(lift, 0.3 * hover_amt);
            y -= 3 * hover_amt * lay.cw / 110;
        }
        let k = lay.cw / 110;
        // The shadow: soft, further and softer as the card rises.
        let off = (1.5 + lift * 9) * k;
        let sw = w * abs(cos(v.face * PI));       // narrow, as the card is, while it turns over
        gfx2d::box_shadow(x + (w - sw) / 2 + off * 0.35, y + off, sw, h, min(w * 0.07, sw / 2), (3 + lift * 12) * k,
                          gfx2d::rgba(0x000000, 0.32 - lift * 0.08));
        let grow = 1 + lift * 0.035;
        let gw = w * grow;
        let gh = h * grow;
        draw_card_at(o.id, x - (gw - w) / 2, y - (gh - h) / 2, gw, gh, v.face, 1.0);
    }

    // Light over the cards: the run under the pointer, where a carried run
    // can go, and a hint.
    gfx2d::layer(gfx2d::LayerDesc { blend: gfx2d::BLEND_ADD, blur: 5 }) {
        if hover_col >= 0 && hover_idx < game.cols[hover_col].len && !drag_on && !drag_pending {
            let col = game.cols[hover_col];
            let v0 = vis[col[hover_idx]];
            let v1 = vis[col[col.len - 1]];
            let up = 3 * hover_amt * lay.cw / 110;
            gfx2d::rounded_rect_outline(v0.x - 2, v0.y - 2 - up, cw + 4, v1.y + ch - v0.y + 4, cw * 0.08, 3,
                                        gfx2d::rgba(0xFFF2B0, 0.55 * hover_amt));
        }
        if drag_on {
            for d in NCOLS {
                if !can_drop(game, drag_col, drag_idx, d) { continue; }
                let n = game.cols[d].len;
                let y = if n == 0 { lay.y0 } else { vis[game.cols[d][n - 1]].y };
                let on = d == target;
                gfx2d::rounded_rect_outline(col_x(d) - 3, y - 3, cw + 6, ch + 6, cw * 0.09, if on { 5.0 } else { 3.0 },
                                            if on { gfx2d::rgba(0x8CF0FF, 0.9) } else { gfx2d::rgba(0x8CF0FF, 0.3 + 0.15 * pulse) });
            }
        }
        if hint_on && hint_move.c >= 0 {
            let m = hint_move;
            let col = game.cols[m.c];
            if m.i < col.len {
                let v0 = vis[col[m.i]];
                let v1 = vis[col[col.len - 1]];
                let n = game.cols[m.d].len;
                let y = if n == 0 { lay.y0 } else { vis[game.cols[m.d][n - 1]].y };
                for k in 2 {
                    let wide = if k == 0 { 10.0 } else { 4.0 };
                    let gold = gfx2d::rgba(0xFFC93C, (0.45 + 0.5 * pulse) * (if k == 0 { 0.6 } else { 1.0 }));
                    gfx2d::rounded_rect_outline(v0.x - 3, v0.y - 3, cw + 6, v1.y + ch - v0.y + 6, cw * 0.09, wide, gold);
                    gfx2d::rounded_rect_outline(col_x(m.d) - 3, y - 3, cw + 6, ch + 6, cw * 0.09, wide, gold);
                }
            }
        }
        if hint_on && hint_stock {
            let groups = (game.stock.len + 9) / 10;
            let x = lay.stock_x - (groups - 1) * lay.stock_dx;
            gfx2d::rounded_rect_outline(x - 3, lay.strip_y - 3, lay.stock_x + sw - x + 6, sh + 6, cw * 0.09, 5,
                                        gfx2d::rgba(0xFFD45A, 0.5 + 0.45 * pulse));
        }
    };
    // The stock's count of deals left, on its top card.
    if game.stock.len > 0 {
        let deals = (game.stock.len + 9) / 10;
        let v = vis[game.stock[game.stock.len - 1]];
        if !moving(v) {
            let cx = lay.stock_x + sw - sw * 0.14;
            let cy = lay.strip_y + sh * 0.1;
            let r = sw * 0.12;
            gfx2d::circle(cx + 1, cy + 2, r, gfx2d::rgba(0x000000, 0.3));
            gfx2d::circle(cx, cy, r, gfx2d::radial(cx - r * 0.3, cy - r * 0.3, r * 1.4, gfx2d::rgb(0xFFE9A8), gfx2d::rgb(0xC9952C)));
            gfx2d::text(cx, cy, str(deals), gfx2d::TextStyle { font: sans, size: r * 1.25, align: gfx2d::ALIGN_CENTER,
                                                                baseline: gfx2d::BASELINE_MIDDLE }, gfx2d::rgb(0x3A2600));
        }
    }
}

fn draw_particles() {
    guard particles.len > 0;
    // The glow, blurred and added, then the sparks themselves.
    gfx2d::layer(gfx2d::LayerDesc { blend: gfx2d::BLEND_ADD, blur: 6 }) {
        for p in particles {
            if p.kind == 2 { continue; }
            let a = clamp(p.life / p.max_life, 0.0, 1.0);
            gfx2d::circle(p.pos.x, p.pos.y, p.size * 3.2, gfx2d::with_alpha(p.color, a * 0.7));
        }
    };
    gfx2d::layer(gfx2d::LayerDesc { blend: gfx2d::BLEND_ADD }) {
        for p in particles {
            if p.kind == 2 { continue; }
            let a = clamp(p.life / p.max_life, 0.0, 1.0);
            if p.kind == 1 {
                let tail = p.pos - p.vel * 0.05;
                gfx2d::line(tail.x, tail.y, p.pos.x, p.pos.y, p.size, gfx2d::with_alpha(p.color, a), gfx2d::CAP_ROUND);
            } else {
                gfx2d::star(p.pos.x, p.pos.y, p.size * 1.8, p.size * 0.6, 4, gfx2d::with_alpha(p.color, a), p.angle);
            }
        }
    };
    for p in particles {
        if p.kind != 2 { continue; }
        let a = clamp(p.life, 0.0, 1.0);
        gfx2d::translate(p.pos.x, p.pos.y) {
            gfx2d::rotate(p.angle) {
                // Turning over as it falls: its width swings.
                let sx = abs(cos(p.angle * 1.7));
                gfx2d::rect(-p.size * sx / 2, -p.size * 0.3, p.size * sx, p.size * 0.6,
                            gfx2d::with_alpha(gfx2d::lighten(p.color, (sx - 0.5) * 0.2), a));
            };
        };
    }
}

fn draw_cascade() {
    if cascade_on && cascade_tex.id != 0 {
        gfx2d::image(cascade_tex, gfx2d::rect_of(0, 0, lay.w, lay.h));
    }
}
