// The cards' artwork: suits as paths, faces with their pips and court
// cards, and the backs, all drawn once into an atlas at the size the
// cards are shown; and the felt, a shader.
import std;
import math;
import vec;
import gfx;
import .rules;

// A card is drawn in units of a 100 x 140 card.
let CU_W = 100.0;
let CU_H = 140.0;
let CARD_ASPECT = 1.4;
let PAD = 4;                 // pixels between cells in the atlas

var spade_path = gfx2d::Path {};
var heart_path = gfx2d::Path {};
var club_path = gfx2d::Path {};
var diamond_path = gfx2d::Path {};
var crown_path = gfx2d::Path {};
var tiara_path = gfx2d::Path {};
var shield_path = gfx2d::Path {};
var serif = gfx2d::Font { 0 };
var sans = gfx2d::Font { 0 };

// The atlas: thirteen ranks across, four suits down, and the backs below.
var atlas = gfx::Texture { 0 };
var atlas_card_w = 0;         // the card's width in pixels it was drawn for
var atlas_back = -1;          // the back it was drawn with

fn init_art() {
    // Each in a 100 x 100 box.
    let ok0 = gfx2d::svg_path(spade_path, "M50 2 C58 18 76 30 88 42 C100 54 102 70 92 81 C83 91 66 91 56 80 C57 90 61 96 68 100 L32 100 C39 96 43 90 44 80 C34 91 17 91 8 81 C-2 70 0 54 12 42 C24 30 42 18 50 2 Z");
    let ok1 = gfx2d::svg_path(heart_path, "M50 96 C38 82 4 62 2 34 C0 14 14 4 28 4 C40 4 47 12 50 22 C53 12 60 4 72 4 C86 4 100 14 98 34 C96 62 62 82 50 96 Z");
    let ok2 = gfx2d::svg_path(diamond_path, "M50 0 C58 16 72 34 88 50 C72 66 58 84 50 100 C42 84 28 66 12 50 C28 34 42 16 50 0 Z");
    gfx2d::circle(club_path, 50, 26, 22);
    gfx2d::circle(club_path, 25, 60, 22);
    gfx2d::circle(club_path, 75, 60, 22);
    gfx2d::circle(club_path, 50, 52, 12);
    let ok3 = gfx2d::svg_path(club_path, "M46 58 C46 80 41 92 32 100 L68 100 C59 92 54 80 54 58 Z");
    assert(ok0 && ok1 && ok2 && ok3);

    // Emblems for the court cards, in a 40 x 26 box.
    let ok4 = gfx2d::svg_path(crown_path, "M2 26 L0 6 L10 14 L20 0 L30 14 L40 6 L38 26 Z");
    gfx2d::circle(crown_path, 0, 5, 2.6);
    gfx2d::circle(crown_path, 20, 0, 3);
    gfx2d::circle(crown_path, 40, 5, 2.6);
    let ok5 = gfx2d::svg_path(tiara_path, "M2 26 C6 16 12 10 20 4 C28 10 34 16 38 26 C30 22 10 22 2 26 Z");
    gfx2d::circle(tiara_path, 20, 3, 3.2);
    gfx2d::circle(tiara_path, 9, 13, 2);
    gfx2d::circle(tiara_path, 31, 13, 2);
    let ok6 = gfx2d::svg_path(shield_path, "M6 0 L34 0 L34 12 C34 20 27 24 20 28 C13 24 6 20 6 12 Z");
    assert(ok4 && ok5 && ok6);

    let dir = resource_dir();
    var ok = false;
    serif, ok = gfx2d::load_font(str(dir, "assets/fonts/NotoSerif-Bold.ttf"));
    if !ok { serif = gfx2d::default_font(); }
    sans, ok = gfx2d::load_font(str(dir, "assets/fonts/NotoSans-Bold.ttf"));
    if !ok { sans = gfx2d::default_font(); }
}

fn ink_of(suit: i64) -> gfx2d::Color {
    if is_red(suit) { gfx2d::rgb(0xC8102E) } else { gfx2d::rgb(0x161A24) }
}

fn pip_paint(suit: i64) -> gfx2d::Paint {
    if is_red(suit) {
        gfx2d::linear(0, 0, 40, 100, gfx2d::rgb(0xEE4057), gfx2d::rgb(0xA90F27))
    } else {
        gfx2d::linear(0, 0, 40, 100, gfx2d::rgb(0x454B5A), gfx2d::rgb(0x0C0E14))
    }
}

// A suit's shape centered at (cx, cy), w units wide, upside down if flip.
fn pip(suit: i64, cx: f64, cy: f64, w: f64, flip: bool) {
    gfx2d::translate(cx, cy) {
        gfx2d::rotate(if flip { PI } else { 0.0 }) {
            gfx2d::scale(w / 100) {
                gfx2d::translate(-50, -50) {
                    let paint = pip_paint(suit);
                    match suit {
                        SPADES => gfx2d::fill(spade_path, paint),
                        HEARTS => gfx2d::fill(heart_path, paint),
                        CLUBS => gfx2d::fill(club_path, paint),
                        _ => gfx2d::fill(diamond_path, paint),
                    }
                };
            };
        };
    };
}

fn rank_name(r: i64) -> const u8[:] {
    match r {
        1 => "A", 11 => "J", 12 => "Q", 13 => "K",
        2 => "2", 3 => "3", 4 => "4", 5 => "5", 6 => "6", 7 => "7", 8 => "8", 9 => "9",
        _ => "10",
    }
}

// The index in the top left corner: the rank over a small pip.
fn index_corner(rank: i64, suit: i64) {
    let ten = rank == 10;
    gfx2d::text(11, 3, rank_name(rank),
                gfx2d::TextStyle { font: serif, size: if ten { 17 } else { 19 }, align: gfx2d::ALIGN_CENTER,
                                   letter_spacing: if ten { -1.6 } else { 0.0 } },
                ink_of(suit));
    pip(suit, 11, 31, 11, false);
}

// The pips of a number card: (x, y) of each, in the box 30..70 by 24..116.
fn pip_spots(rank: i64) -> float2[>..] {
    var s: float2[>..] = [];
    let L = 31.0;
    let C = 50.0;
    let R = 69.0;
    let T = 26.0;
    let B = 114.0;
    let M = 70.0;
    fn p(x: f64, y: f64) -> float2 { float2 { x as f32, y as f32 } }
    match rank {
        2 => { s.push(p(C, T)); s.push(p(C, B)); },
        3 => { s.push(p(C, T)); s.push(p(C, M)); s.push(p(C, B)); },
        4 => { s.push(p(L, T)); s.push(p(R, T)); s.push(p(L, B)); s.push(p(R, B)); },
        5 => { s.push(p(L, T)); s.push(p(R, T)); s.push(p(C, M)); s.push(p(L, B)); s.push(p(R, B)); },
        6 => { for y in [T, M, B] { s.push(p(L, y)); s.push(p(R, y)); } },
        7 => { for y in [T, M, B] { s.push(p(L, y)); s.push(p(R, y)); } s.push(p(C, (T + M) / 2)); },
        8 => {
            for y in [T, M, B] { s.push(p(L, y)); s.push(p(R, y)); }
            s.push(p(C, (T + M) / 2));
            s.push(p(C, (M + B) / 2));
        },
        9 => {
            for k in 4 { let y = T + (B - T) * k / 3; s.push(p(L, y)); s.push(p(R, y)); }
            s.push(p(C, M));
        },
        10 => {
            for k in 4 { let y = T + (B - T) * k / 3; s.push(p(L, y)); s.push(p(R, y)); }
            s.push(p(C, T + (B - T) / 6));
            s.push(p(C, B - (B - T) / 6));
        },
        _ => {},
    }
    s
}

fn card_base() {
    gfx2d::rounded_rect(0, 0, CU_W, CU_H, 7, gfx2d::linear(0, 0, 30, CU_H, gfx2d::rgb(0xFFFFFF), gfx2d::rgb(0xF1EDE3)));
    gfx2d::rounded_rect_outline(0.5, 0.5, CU_W - 1, CU_H - 1, 6.6, 0.9, gfx2d::rgba(0x000000, 0.28));
}

fn court(rank: i64, suit: i64) {
    let red = is_red(suit);
    let x = 21.0;
    let y = 12.0;
    let w = 58.0;
    let h = 116.0;
    let top = if red { gfx2d::rgb(0xFFF5E8) } else { gfx2d::rgb(0xF0F4FB) };
    let bottom = if red { gfx2d::rgb(0xF3D3C3) } else { gfx2d::rgb(0xCFD9EC) };
    let gold = gfx2d::rgb(0xC69A2B);
    let gold_paint = gfx2d::linear(0, 0, 0, 26, gfx2d::rgb(0xFBE38E), gfx2d::rgb(0xB8861C));
    gfx2d::rounded_rect(x, y, w, h, 4, gfx2d::linear(x, y, x + 20, y + h, top, bottom));
    // A lattice, faint, behind the figure.
    gfx2d::clip_rounded_rect(x, y, w, h, 4) {
        let faint = if red { gfx2d::rgba(0xC8102E, 0.07) } else { gfx2d::rgba(0x1B2A55, 0.07) };
        var k = -12;
        while k < 14 {
            let o = k * 9.0;
            gfx2d::line(x + o, y, x + o + h, y + h, 0.8, faint);
            gfx2d::line(x + w - o, y, x + w - o - h, y + h, 0.8, faint);
            k++;
        }
    };
    gfx2d::rounded_rect_outline(x, y, w, h, 4, 1.4, gold);
    gfx2d::rounded_rect_outline(x + 2.6, y + 2.6, w - 5.2, h - 5.2, 2.5, 0.5, gfx2d::with_alpha(gold, 0.8));
    // The figure's half, then the same turned about the middle.
    for half in 2 {
        gfx2d::rotate_about(if half == 1 { PI } else { 0.0 }, 50, 70) {
            // The emblem.
            gfx2d::translate(50 - 11, 17.5) {
                gfx2d::scale(22.0 / 40) {
                    let edge = gfx2d::rgba(0x7A5510, 0.8);
                    if rank == 13 {
                        gfx2d::fill(crown_path, gold_paint);
                        gfx2d::stroke(crown_path, 1.2, edge);
                    } else if rank == 12 {
                        gfx2d::fill(tiara_path, gold_paint);
                        gfx2d::stroke(tiara_path, 1.2, edge);
                    } else {
                        gfx2d::fill(shield_path, gold_paint);
                        gfx2d::stroke(shield_path, 1.2, edge);
                    }
                };
            };
            if rank == 11 { pip(suit, 50, 25, 7, false); }
            // The letter, large, with a soft shadow.
            let st = gfx2d::TextStyle { font: serif, size: 27, align: gfx2d::ALIGN_CENTER, baseline: gfx2d::BASELINE_MIDDLE };
            gfx2d::text(50.5, 48.5, rank_name(rank), st, gfx2d::rgba(0x000000, 0.18));
            gfx2d::text(50, 48, rank_name(rank), st, ink_of(suit));
            pip(suit, 33, 46, 7, false);
            pip(suit, 67, 46, 7, false);
        };
    }
    gfx2d::line(x + 6, 70, x + w - 6, 70, 0.6, gfx2d::with_alpha(gold, 0.7));
    gfx2d::circle(50, 70, 1.6, gold);
}

fn draw_face(rank: i64, suit: i64) {
    card_base();
    index_corner(rank, suit);
    gfx2d::rotate_about(PI, 50, 70) { index_corner(rank, suit); };
    if rank == 1 {
        let big = if suit == SPADES { 52.0 } else { 40.0 };
        let ring = gfx2d::with_alpha(ink_of(suit), 0.18);
        gfx2d::circle_outline(50, 70, 31, 1.2, ring);
        gfx2d::circle_outline(50, 70, 34, 0.5, ring);
        pip(suit, 50, 70, big, false);
    } else if rank >= 11 {
        court(rank, suit);
    } else {
        for q in pip_spots(rank) { pip(suit, q.x, q.y, 19, q.y > 71); }
    }
}

struct BackStyle { light: i64, dark: i64 }
// In the order of their names in the settings (hud.goose).
let BACKS: BackStyle[5] = [
    BackStyle { 0x2E5BBA, 0x0E1F52 },
    BackStyle { 0xB3243A, 0x520A16 },
    BackStyle { 0x178A60, 0x06392A },
    BackStyle { 0x7340A8, 0x2A1048 },
    BackStyle { 0x4A5263, 0x16191F },
];

fn draw_back(style: i64) {
    let b = BACKS[style];
    let light = gfx2d::rgb(b.light);
    let dark = gfx2d::rgb(b.dark);
    let gold = gfx2d::rgb(0xE3C063);
    gfx2d::rounded_rect(0, 0, CU_W, CU_H, 7, gfx2d::linear(0, 0, 30, CU_H, gfx2d::rgb(0xFFFFFF), gfx2d::rgb(0xEDE8DC)));
    gfx2d::rounded_rect_outline(0.5, 0.5, CU_W - 1, CU_H - 1, 6.6, 0.9, gfx2d::rgba(0x000000, 0.28));
    let m = 5.5;
    let iw = CU_W - 2 * m;
    let ih = CU_H - 2 * m;
    gfx2d::rounded_rect(m, m, iw, ih, 4, gfx2d::radial(50, 52, 95, light, dark));
    gfx2d::clip_rounded_rect(m, m, iw, ih, 4) {
        // A lattice of fine lines, and a dot where they cross.
        let lc = gfx2d::rgba(0xFFFFFF, 0.11);
        var k = -20;
        while k < 22 {
            let o = k * 8.0;
            gfx2d::line(o, 0, o + CU_H, CU_H, 0.7, lc);
            gfx2d::line(CU_W - o, 0, CU_W - o - CU_H, CU_H, 0.7, lc);
            k++;
        }
        // A sheen across the top left.
        gfx2d::rect(0, 0, CU_W, CU_H, gfx2d::linear(0, 0, 60, 80, gfx2d::rgba(0xFFFFFF, 0.16), gfx2d::rgba(0xFFFFFF, 0.0)));
    };
    gfx2d::rounded_rect_outline(m + 2.5, m + 2.5, iw - 5, ih - 5, 2.5, 0.8, gfx2d::with_alpha(gold, 0.85));
    // The medallion: a web, and its spider.
    let cx = 50.0;
    let cy = 70.0;
    gfx2d::circle(cx, cy, 25, gfx2d::radial(cx, cy - 6, 30, gfx2d::lighten(light, 0.06), dark));
    gfx2d::circle_outline(cx, cy, 25, 1.4, gold);
    gfx2d::circle_outline(cx, cy, 22.5, 0.5, gfx2d::with_alpha(gold, 0.6));
    let web = gfx2d::with_alpha(gfx2d::rgb(0xF5E6B8), 0.75);
    let spokes = 10;
    for i in spokes {
        let a = i * TAU / spokes;
        gfx2d::line(cx, cy, cx + cos(a) * 21, cy + sin(a) * 21, 0.45, web);
    }
    var ring = gfx2d::Path {};
    for rr in [6.0, 10.5, 15.0, 19.5] {
        for i in spokes + 1 {
            let a = i * TAU / spokes;
            let x = cx + cos(a) * rr;
            let y = cy + sin(a) * rr;
            if i == 0 {
                gfx2d::move_to(ring, x, y);
            } else {
                // Each thread sags a little toward the middle.
                let am = (i - 0.5) * TAU / spokes;
                gfx2d::quad_to(ring, cx + cos(am) * rr * 0.86, cy + sin(am) * rr * 0.86, x, y);
            }
        }
    }
    gfx2d::stroke(ring, 0.45, web);
    // The spider.
    let body = gfx2d::rgb(0x0B0B10);
    for side in 2 {
        let sx = if side == 0 { -1.0 } else { 1.0 };
        for leg in 4 {
            let ay = cy - 2 + leg * 1.6;
            let kx = cx + sx * (5.5 + leg * 0.5);
            let ky = cy - 6 + leg * 4.0;
            let fx = cx + sx * (8.5 + (1.5 - abs(leg - 1.5)) * 1.2);
            let fy = cy - 9 + leg * 7.0;
            var pts: float2[3] = [float2 { cx, ay as f32 }, float2 { kx as f32, ky as f32 },
                                  float2 { fx as f32, fy as f32 }];
            gfx2d::polyline(pts, 0.9, gold, gfx2d::CAP_ROUND, gfx2d::JOIN_ROUND);
        }
    }
    gfx2d::ellipse(cx, cy + 3.2, 3.6, 4.6, body);
    gfx2d::ellipse_outline(cx, cy + 3.2, 3.6, 4.6, 0.7, gold);
    gfx2d::circle(cx, cy - 2.6, 2.3, body);
    gfx2d::circle_outline(cx, cy - 2.6, 2.3, 0.6, gold);
    gfx2d::circle(cx - 0.9, cy + 1.5, 1.0, gfx2d::rgba(0xFFFFFF, 0.25));
}

// Where a card's picture is in the atlas.
fn cell_w() -> i64 { atlas_card_w + PAD * 2 }
fn cell_h() -> i64 { (atlas_card_w * CARD_ASPECT) as i64 + 1 + PAD * 2 }
fn face_src(rank: i64, suit: i64) -> gfx2d::Rect {
    gfx2d::rect_of((rank - 1) * cell_w() + PAD, suit * cell_h() + PAD, atlas_card_w, atlas_card_w * CARD_ASPECT)
}
fn back_src() -> gfx2d::Rect {
    gfx2d::rect_of(PAD, 4 * cell_h() + PAD, atlas_card_w, atlas_card_w * CARD_ASPECT)
}

// The atlas drawn for cards w pixels wide, with back style `back`, unless
// it already is.
fn ensure_atlas(w: i64, back: i64) {
    if w == atlas_card_w && back == atlas_back && atlas.id != 0 { return; }
    if atlas.id != 0 && w != atlas_card_w { gfx::release(atlas); atlas = gfx::Texture { 0 }; }
    atlas_card_w = w;
    atlas_back = back;
    if atlas.id == 0 { atlas = gfx::render_target(13 * cell_w(), 5 * cell_h(), gfx::RGBA8); }
    let s = w / CU_W;
    gfx2d::draw_into(atlas, gfx2d::TRANSPARENT, 4) {
        for suit in 4 {
            for r in 13 {
                gfx2d::translate(((r * cell_w() + PAD) as f64), ((suit * cell_h() + PAD) as f64)) {
                    gfx2d::scale(s) { draw_face(r + 1, suit); };
                };
            }
        }
        gfx2d::translate(PAD as f64, (4 * cell_h() + PAD) as f64) {
            gfx2d::scale(s) { draw_back(back); };
        };
    };
}

// --- the felt -------------------------------------------------------------------

var felt_fx = gfx2d::Effect { 0 };

// In the order of their names in the settings (hud.goose).
let FELTS: i64[5] = [
    0x1E7A46,    // Classic green
    0x1B5E8C,    // Ocean blue
    0x7A2335,    // Burgundy
    0x1F6F6A,    // Teal
    0x3A3F4A,    // Slate
];

fn init_felt() {
    felt_fx = gfx2d::effect(embed_shader("frag", gfx2d::EFFECT_HEAD, """
        float hash(vec2 p) {
            p = fract(p * vec2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }
        float noise(vec2 p) {
            vec2 i = floor(p);
            vec2 f = fract(p);
            vec2 u = f * f * (3.0 - 2.0 * f);
            return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
                       mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
        }
        float fbm(vec2 p) {
            float v = 0.0;
            float a = 0.5;
            for (int k = 0; k < 5; k++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
            return v;
        }
        vec4 effect(vec2 px, vec2 uv) {
            vec3 base = params[0].rgb;
            float scale = params[0].w;               // pixels per unit, so the grain keeps its size
            vec2 q = px / scale;
            // Fibres: fine grain, stretched a little, and a slow mottle.
            float grain = noise(q * vec2(1.4, 0.9)) * 0.5 + noise(q * vec2(0.7, 2.2) + 3.7) * 0.5;
            float mottle = fbm(q * 0.012);
            // A lamp above the middle of the table, and the corners in shade.
            vec2 c = (uv - vec2(0.5, 0.38)) * vec2(size.x / size.y, 1.0);
            float d = length(c);
            float light = 1.18 - 0.62 * smoothstep(0.0, 1.05, d);
            vec3 col = base * light * (0.90 + 0.12 * grain + 0.16 * (mottle - 0.5));
            // A touch of warmth where the light falls.
            col += vec3(0.05, 0.04, 0.0) * (1.0 - smoothstep(0.0, 0.6, d));
            return vec4(col, 1.0);
        }
    """, gfx2d::EFFECT_TAIL));
}

// The felt doesn't change while the window keeps its size, so the shader
// draws it into a texture once, and each frame draws that.
var felt_tex = gfx::Texture { 0 };
var felt_w = 0;
var felt_h = 0;
var felt_color = -1;
var felt_grain = 0.0;

fn ensure_felt(w: i64, h: i64, color: i64, grain: f64) {
    if felt_tex.id != 0 && w == felt_w && h == felt_h && color == felt_color && grain == felt_grain { return; }
    if felt_tex.id != 0 && (w != felt_w || h != felt_h) { gfx::release(felt_tex); felt_tex = gfx::Texture { 0 }; }
    if felt_tex.id == 0 { felt_tex = gfx::render_target(w, h, gfx::RGBA8); }
    felt_w = w;
    felt_h = h;
    felt_color = color;
    felt_grain = grain;
    let c = gfx2d::to_float4(gfx2d::rgb(color));
    let look = gfx2d::EffectLook { params: [float4 { c.x, c.y, c.z, grain as f32 }, float4_0, float4_0, float4_0], .. };
    gfx2d::draw_into(felt_tex, gfx2d::BLACK) {
        gfx2d::effect_rect(felt_fx, gfx2d::rect_of(0, 0, w, h), look);
    };
}

fn draw_felt(w: f64, h: f64) {
    gfx2d::image(felt_tex, gfx2d::rect_of(0, 0, w, h));
}
