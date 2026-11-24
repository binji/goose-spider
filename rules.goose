// The rules of Spider: two decks, ten columns, runs built down regardless
// of suit, but moved only while they are one suit; a full run from king to
// ace in one suit leaves the table. No graphics here.
import std;

let NCARDS = 104;
let NCOLS = 10;
let NSETS = 8;            // runs of thirteen: two decks
let START_SCORE = 500;

// Suits: even are black, odd red, so that the two-suit game is spades and
// hearts.
let SPADES = 0;
let HEARTS = 1;
let CLUBS = 2;
let DIAMONDS = 3;

struct Game {
    nsuits: i64 = 1,
    seed: u64 = 0,
    cols: u8[..104][10],
    up: bool[104],             // face up, by card id
    stock: u8[..104],          // the last ten are dealt next
    found: u8[..104],          // the completed runs, thirteen each, ace first
    score: i64 = 500,
    moves: i64 = 0,
}

// A card id is 0..103: its set of thirteen and its rank in it. The set's
// suit depends on how many suits the game is played with.
fn rank_of(id: i64) -> i64 { id % 13 + 1 }
fn set_of(id: i64) -> i64 { id / 13 }
fn suit_of(g: Game, id: i64) -> i64 {
    let set = set_of(id);
    if g.nsuits == 1 { SPADES } else if g.nsuits == 2 { set % 2 } else { set % 4 }
}
fn is_red(suit: i64) -> bool { suit % 2 == 1 }

fn top_of(g: Game, c: i64) -> i64 {
    let n = g.cols[c].len;
    if n == 0 { -1 } else { g.cols[c][n - 1] }
}

fn new_game(nsuits: i64, seed: u64) -> Game {
    var g = Game { nsuits: nsuits, seed: seed, .. };
    var deck: u8[104] = [0; 104];
    for i in NCARDS { deck[i] = i as u8; }
    var r = rng { seed };
    shuffle(deck, r);
    // 54 cards to the table, the first four columns six deep, the rest five;
    // the last card of each face up. The other 50 are the stock.
    var k = 0;
    for row in 6 {
        for c in NCOLS {
            if row == 5 && c >= 4 { continue; }
            g.cols[c].push(deck[k]);
            k++;
        }
    }
    for c in NCOLS { g.up[top_of(g, c)] = true; }
    while k < NCARDS { g.stock.push(deck[k]); k++; }
    g
}

// The first index of the run at the end of column c that can be picked up:
// face up, each card one lower than the one before, in one suit.
fn movable_from(g: Game, c: i64) -> i64 {
    let col = g.cols[c];
    if col.len == 0 { return 0; }
    var i = col.len - 1;
    while i > 0 {
        let a = col[i - 1] as i64;
        let b = col[i] as i64;
        if !g.up[a] || rank_of(a) != rank_of(b) + 1 || suit_of(g, a) != suit_of(g, b) { break; }
        i--;
    }
    i
}

fn can_pick(g: Game, c: i64, i: i64) -> bool {
    i >= 0 && i < g.cols[c].len && g.up[g.cols[c][i]] && i >= movable_from(g, c)
}

// Whether the run from (c, i) may go onto column d.
fn can_drop(g: Game, c: i64, i: i64, d: i64) -> bool {
    if c == d || !can_pick(g, c, i) { return false; }
    let t = top_of(g, d);
    if t < 0 { return true; }
    rank_of(t) == rank_of(g.cols[c][i]) + 1
}

fn empty_columns(g: Game) -> i64 {
    var n = 0;
    for c in NCOLS { if g.cols[c].len == 0 { n++; } }
    n
}

fn won(g: Game) -> bool { g.found.len == NCARDS }

// What happened in a step, for the sounds and the effects.
struct Outcome {
    completed: i64 = 0,        // runs that left the table
    completed_col: i64 = -1,   // the last column one left from
    revealed: i64 = 0,         // cards turned up
}

// Column c's last card turned up, if it is down.
fn reveal(g: Game&, c: i64, out: Outcome&) {
    let t = top_of(g, c);
    if t >= 0 && !g.up[t] { g.up[t] = true; out.revealed++; }
}

// A full run, king down to ace in one suit, at the end of column c leaves
// for the foundation, ace first.
fn complete(g: Game&, c: i64, out: Outcome&) {
    let n = g.cols[c].len;
    if n < 13 { return; }
    let from = movable_from(g, c);
    if n - from < 13 { return; }
    let k = g.cols[c][n - 13] as i64;
    if rank_of(k) != 13 { return; }
    var i = n - 1;
    while i >= n - 13 { g.found.push(g.cols[c][i]); i--; }
    g.cols[c].resize(n - 13);
    g.score += 100;
    out.completed++;
    out.completed_col = c;
    reveal(g, c, out);
}

fn move_run(g: Game&, c: i64, i: i64, d: i64) -> Outcome {
    var out = Outcome { .. };
    let n = g.cols[c].len;
    for k in i..n { g.cols[d].push(g.cols[c][k]); }
    g.cols[c].resize(i);
    g.score -= 1;
    g.moves++;
    reveal(g, c, out);
    out
}

// Every finished run off the table: after a move or a deal, separately, so
// that the table can show the cards arriving before they leave.
fn complete_all(g: Game&, out: Outcome&) {
    for c in NCOLS { complete(g, c, out); }
}

fn can_deal(g: Game, allow_empty: bool) -> bool {
    g.stock.len > 0 && (allow_empty || empty_columns(g) == 0)
}

// One card from the stock onto each column, face up.
fn deal(g: Game&) -> Outcome {
    var out = Outcome { .. };
    for c in NCOLS {
        if g.stock.len == 0 { break; }
        let id = g.stock[g.stock.len - 1];
        g.stock.resize(g.stock.len - 1);
        g.cols[c].push(id);
        g.up[id] = true;
    }
    g.score -= 1;
    g.moves++;
    out
}

// --- hints -------------------------------------------------------------------

struct Move { c: i64, i: i64, d: i64, value: i64 }

// How worthwhile moving the run at (c, i) onto d is; 0 when it gains
// nothing (breaking a run in its suit, swapping between equals, a whole
// column onto an empty one).
fn move_value(g: Game, c: i64, i: i64, d: i64) -> i64 {
    let id = g.cols[c][i] as i64;
    let suit = suit_of(g, id);
    let t = top_of(g, d);
    let onto_same = t >= 0 && suit_of(g, t) == suit;
    var v = 0;
    if i > 0 {
        let p = g.cols[c][i - 1] as i64;
        if g.up[p] {
            // The run already sits on a card one higher.
            if rank_of(p) == rank_of(id) + 1 {
                if suit_of(g, p) == suit { return 0; }      // breaks its own suit's run
                if !onto_same { return 0; }                // from one wrong suit to another
                v += 40;                                   // onto its own suit: better
            } else {
                v += 5;
            }
        } else {
            v += 30;                                       // turns a card up
        }
    } else {
        if t < 0 { return 0; }                             // a whole column to an empty one
        v += 25;                                           // empties a column
    }
    if t < 0 {
        v -= 12;                                           // spends an empty column
        if v <= 0 { v = 1; }
    } else if onto_same {
        v += 50;
    } else {
        v += 10;
    }
    // Longer runs moved in their suit, a little better.
    v += g.cols[c].len - i;
    v
}

// Every worthwhile move, best first.
fn hints(g: Game) -> Move[>..] {
    var out: Move[>..] = [];
    for c in NCOLS {
        let n = g.cols[c].len;
        if n == 0 { continue; }
        for i in movable_from(g, c)..n {
            var tried_empty = false;
            for d in NCOLS {
                if !can_drop(g, c, i, d) { continue; }
                if g.cols[d].len == 0 {
                    if tried_empty { continue; }        // one empty column is as good as another
                    tried_empty = true;
                }
                let v = move_value(g, c, i, d);
                if v > 0 { out.push(Move { c, i, d, v }); }
            }
        }
    }
    sort(out) { a, b => a.value > b.value };
    out
}

// The best place for the run at (c, i), for a click: onto its own suit,
// else onto any card, else an empty column. -1 if none.
fn best_drop(g: Game, c: i64, i: i64) -> i64 {
    var best = -1;
    var best_v = -1;
    let suit = suit_of(g, g.cols[c][i]);
    for k in NCOLS {
        let d = (c + 1 + k) % NCOLS;
        if !can_drop(g, c, i, d) { continue; }
        let t = top_of(g, d);
        let v = if t < 0 { 1 } else if suit_of(g, t) == suit { 3 + g.cols[d].len - movable_from(g, d) } else { 2 };
        if v > best_v { best = d; best_v = v; }
    }
    best
}

// With nothing better to do and an empty column in the way of a deal:
// moves that fill it, keeping runs whole where they can, best first.
fn fill_moves(g: Game) -> Move[>..] {
    var out: Move[>..] = [];
    var empty = -1;
    for c in NCOLS { if g.cols[c].len == 0 && empty < 0 { empty = c; } }
    if empty < 0 { return out; }
    for c in NCOLS {
        let n = g.cols[c].len;
        if n == 0 { continue; }
        let start = movable_from(g, c);
        // The whole run, if it leaves something behind; and its last card alone.
        if start > 0 {
            out.push(Move { c, start, empty, n + (if g.up[g.cols[c][start - 1]] { 20 } else { 40 }) });
        }
        if n >= 2 && n - 1 != start {
            out.push(Move { c, n - 1, empty, n });
        }
    }
    sort(out) { a, b => a.value > b.value };
    out
}

// A position, as a number: the columns' cards and which are face up.
fn position_hash(g: Game) -> u64 {
    var h: u64 = 0x9E3779B97F4A7C15;
    for c in NCOLS {
        for id in g.cols[c] { h = hash_combine(h, hash((id as u64) * 2 + (if g.up[id] { 1 } else { 0 }))); }
        h = hash_combine(h, 0xFFFF);
    }
    hash_combine(h, g.stock.len as u64)
}

// The position after a move, its finished runs gone.
fn after_move(g: Game, m: Move) -> Game {
    var h = g;
    var o = move_run(h, m.c, m.i, m.d);
    complete_all(h, o);
    h
}
