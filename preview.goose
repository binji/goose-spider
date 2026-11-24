// Draws some of the cards large on the felt, for looking at the artwork:
//   tools/run.sh preview.goose -- shot.png
import std;
import os;
import math;
import vec;
import gfx from "../goose_gfx";
import gfx2d from "../goose_gfx2d";
import art;

fn main() {
    let argv = args();
    guard gfx::open("preview", 1600, 1000) else { return; }
    init_art();
    init_felt();
    var n = 0;
    while gfx::frame() {
        ensure_atlas(300, 0);
        let size = gfx::screen_size();
        ensure_felt(size.x, size.y, FELTS[0], 1.0);
        gfx2d::frame(gfx2d::BLACK) {
            draw_felt(size.x, size.y);
            gfx2d::image(atlas, gfx2d::rect_of(10, 10, 4 * cell_w(), 2 * cell_h()), gfx2d::rect_of(9 * cell_w(), 0, 4 * cell_w(), 2 * cell_h()));
            gfx2d::image(atlas, gfx2d::rect_of(10, 20 + 2 * cell_h(), 2 * cell_w(), cell_h()), gfx2d::rect_of(0, 4 * cell_h(), 2 * cell_w(), cell_h()));
            gfx2d::image(atlas, gfx2d::rect_of(20 + 2 * cell_w(), 20 + 2 * cell_h(), 2 * cell_w(), cell_h()), gfx2d::rect_of(0, 0, 2 * cell_w(), cell_h()));
        };
        n++;
        if n == 3 { if argv.len > 1 { gfx::screenshot(argv[1]); } break; }
    }
    gfx::close();
}
