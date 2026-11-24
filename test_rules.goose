// Plays games by always taking the best hint, dealing when stuck: checks
// that the rules keep every card somewhere, exactly once.
import std;
import rules;

fn check(g: Game) {
    var seen: bool[104] = [false; 104];
    var n = 0;
    for c in NCOLS { for id in g.cols[c] { assert(!seen[id]); seen[id] = true; n++; } }
    for id in g.stock { assert(!seen[id]); seen[id] = true; n++; }
    for id in g.found { assert(!seen[id]); seen[id] = true; n++; }
    assert(n == 104);
}

fn main() {
    var wins = 0;
    for s in 20 {
        var g = new_game(1, (s * 7919 + 1) as u64);
        check(g);
        var steps = 0;
        var seen_moves = 0;
        while steps < 2000 && !won(g) {
            let hs = hints(g);
            if hs.len > 0 && seen_moves < 60 {
                let m = hs[0];
                var o = move_run(g, m.c, m.i, m.d);
                complete_all(g, o);
                seen_moves++;
            } else if !can_deal(g, false) && g.stock.len > 0 && fill_moves(g).len > 0 {
                let m = fill_moves(g)[0];
                var o = move_run(g, m.c, m.i, m.d);
                complete_all(g, o);
            } else if can_deal(g, false) {
                var o = deal(g);
                complete_all(g, o);
                seen_moves = 0;
            } else { break; }
            check(g);
            steps++;
        }
        if won(g) { wins++; }
        print("seed ", s, ": found ", g.found.len / 13, " score ", g.score, " moves ", g.moves);
    }
    print("wins ", wins);
}
