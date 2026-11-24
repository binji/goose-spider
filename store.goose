// Settings, statistics and the game in progress, kept between runs in a
// small text file: `key value...` a line.
import std;
import os;
import .rules;

struct Settings {
    back: i64 = 0,
    felt: i64 = 0,
    sound: bool = true,
    volume: f64 = 0.8,
    speed: f64 = 1.0,             // animation speed
    empty_deal: bool = false,     // deal even with an empty column
    nsuits: i64 = 1,              // the difficulty of the next game
}

struct Stats {
    played: i64 = 0,
    won: i64 = 0,
    best_score: i64 = 0,
    best_time: f64 = 0.0,         // seconds; 0 for none
    fewest_moves: i64 = 0,
    streak: i64 = 0,              // wins in a row now (negative: losses)
    best_streak: i64 = 0,
}

var settings = Settings { .. };
var stats: Stats[3] = [Stats { .. }; 3];
var save_dir: u8[>..] = [];
var no_save = false;              // set by --no-save, for recordings

fn difficulty_index(nsuits: i64) -> i64 { if nsuits == 1 { 0 } else if nsuits == 2 { 1 } else { 2 } }

fn find_save_dir() {
    save_dir.clear();
    var base: u8[>..] = [];
    if env("APPDATA", base) && base.len > 0 {
        format(save_dir, base, "/GooseSpider");
    } else {
        var xdg: u8[>..] = [];
        if env("XDG_DATA_HOME", xdg) && xdg.len > 0 {
            format(save_dir, xdg, "/goose-spider");
        } else {
            var home: u8[>..] = [];
            if env("HOME", home) && home.len > 0 {
                make_dir(str(home, "/.local"));
                make_dir(str(home, "/.local/share"));
                format(save_dir, home, "/.local/share/goose-spider");
            } else {
                format(save_dir, ".");
            }
        }
    }
    make_dir(save_dir);
}

fn file_path(name: const u8[:]) -> u8[>..] { str(save_dir, "/", name) }

fn num(w: const u8[:]) -> i64 {
    let v, ok = parse_int(w);
    if ok { v } else { 0 }
}
fn flt(w: const u8[:]) -> f64 {
    let v, ok = parse_flt(w);
    if ok { v } else { 0.0 }
}

fn save_settings() {
    if no_save { return; }
    var out: u8[>..] = [];
    let s = settings;
    format(out, "back ", s.back, "\nfelt ", s.felt, "\nsound ", if s.sound { 1 } else { 0 },
           "\nvolume ", s.volume, "\nspeed ", s.speed, "\nempty_deal ", if s.empty_deal { 1 } else { 0 },
           "\nnsuits ", s.nsuits, "\n");
    for st, k in stats {
        format(out, "stats ", k, " ", st.played, " ", st.won, " ", st.best_score, " ", st.best_time, " ",
               st.fewest_moves, " ", st.streak, " ", st.best_streak, "\n");
    }
    write_file_atomic(file_path("settings.txt"), out);
}

fn load_settings() {
    var text: u8[>..] = [];
    if !read_file(file_path("settings.txt"), text) { return; }
    each_split(text, '\n') {
        let w = words(it);
        if w.len >= 2 {
            let k = w[0];
            if k == "back" { settings.back = clamp(num(w[1]), 0, 4); }
            else if k == "felt" { settings.felt = clamp(num(w[1]), 0, 4); }
            else if k == "sound" { settings.sound = num(w[1]) != 0; }
            else if k == "volume" { settings.volume = clamp(flt(w[1]), 0.0, 1.0); }
            else if k == "speed" { settings.speed = clamp(flt(w[1]), 0.25, 3.0); }
            else if k == "empty_deal" { settings.empty_deal = num(w[1]) != 0; }
            else if k == "nsuits" {
                let n = num(w[1]);
                settings.nsuits = if n == 2 || n == 4 { n } else { 1 };
            } else if k == "stats" && w.len >= 9 {
                let i = clamp(num(w[1]), 0, 2);
                stats[i] = Stats { played: num(w[2]), won: num(w[3]), best_score: num(w[4]), best_time: flt(w[5]),
                                   fewest_moves: num(w[6]), streak: num(w[7]), best_streak: num(w[8]) };
            }
        }
    };
}

// The game in progress: its cards, place by place, and the clock.
fn save_game(g: Game, elapsed: f64, counted: bool) {
    if no_save { return; }
    var out: u8[>..] = [];
    format(out, "nsuits ", g.nsuits, "\nseed ", g.seed, "\nscore ", g.score, "\nmoves ", g.moves,
           "\nelapsed ", elapsed, "\ncounted ", if counted { 1 } else { 0 }, "\n");
    for c in NCOLS {
        format(out, "col");
        for id in g.cols[c] { format(out, " ", id, if g.up[id] { "u" } else { "d" }); }
        format(out, "\n");
    }
    format(out, "stock");
    for id in g.stock { format(out, " ", id); }
    format(out, "\nfound");
    for id in g.found { format(out, " ", id); }
    format(out, "\n");
    write_file_atomic(file_path("game.txt"), out);
}

fn clear_saved_game() {
    if no_save { return; }
    delete_file(file_path("game.txt"));
}

// The saved game, if there is one and it holds every card once.
fn load_game(g: Game&, elapsed: f64&, counted: bool&) -> bool {
    var text: u8[>..] = [];
    if !read_file(file_path("game.txt"), text) { return false; }
    var h = Game { .. };
    var col = 0;
    var seen: bool[104] = [false; 104];
    var count = 0;
    var bad = false;
    fn take(w: const u8[:]) -> i64 {
        let id = num(w);
        if id < 0 || id >= NCARDS || seen[id] { bad = true; return 0; }
        seen[id] = true;
        count++;
        id
    }
    each_split(text, '\n') {
        let w = words(it);
        if w.len >= 1 {
            let k = w[0];
            if k == "nsuits" && w.len >= 2 {
                let n = num(w[1]);
                h.nsuits = if n == 2 || n == 4 { n } else { 1 };
            } else if k == "seed" && w.len >= 2 {
                let v, ok = parse_uint(w[1]);
                h.seed = v;
            } else if k == "score" && w.len >= 2 { h.score = num(w[1]); }
            else if k == "moves" && w.len >= 2 { h.moves = num(w[1]); }
            else if k == "elapsed" && w.len >= 2 { elapsed = flt(w[1]); }
            else if k == "counted" && w.len >= 2 { counted = num(w[1]) != 0; }
            else if k == "col" && col < NCOLS {
                for i in 1..w.len {
                    let s = w[i];
                    if s.len < 2 { bad = true; continue; }
                    let id = take(s[..s.len - 1]);
                    if bad { continue; }
                    h.cols[col].push(id as u8);
                    h.up[id] = s[s.len - 1] == 'u';
                }
                col++;
            } else if k == "stock" {
                for i in 1..w.len { let id = take(w[i]); if !bad { h.stock.push(id as u8); } }
            } else if k == "found" {
                for i in 1..w.len { let id = take(w[i]); if !bad { h.found.push(id as u8); h.up[id] = true; } }
            }
        }
    };
    if bad || count != NCARDS || col != NCOLS || won(h) { return false; }
    g = h;
    true
}

fn record_result(nsuits: i64, did_win: bool, score: i64, seconds: f64, moves: i64) {
    let st .= stats[difficulty_index(nsuits)];
    st.played++;
    if did_win {
        st.won++;
        st.best_score = max(st.best_score, score);
        if st.best_time == 0 || seconds < st.best_time { st.best_time = seconds; }
        if st.fewest_moves == 0 || moves < st.fewest_moves { st.fewest_moves = moves; }
        st.streak = if st.streak > 0 { st.streak + 1 } else { 1 };
        st.best_streak = max(st.best_streak, st.streak);
    } else {
        st.streak = if st.streak < 0 { st.streak - 1 } else { -1 };
    }
    save_settings();
}
