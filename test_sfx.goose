// Checks that every sound effect was made: the mixer refuses PCM out of range.
import std;
import gfx from "../goose_gfx";
import audio;
import sfx;

fn main() {
    let ok = audio::open_offline();
    sound_on = ok;
    if !ok { print("no audio: ", audio::error()); return; }
    make_sounds();
    let all = [snd_place, snd_deal, snd_flip, snd_click, snd_nope, snd_chime, snd_win, snd_hint];
    for s, k in all { if s.id == 0 { print("sound ", k, " failed: ", audio::error()); } }
    // Mix them all at once, as a busy moment would, and look at the peak.
    for s in all { audio::play(s, 0.8); }
    var out: f32[>..] = [];
    for i in 48000 * 2 * 2 { out.push(0.0); }
    audio::render(out);
    var peak = 0.0;
    for x in out { peak = max(peak, abs(x as f64)); }
    print("made ", all.len, " sounds; peak of all together ", peak);
    audio::close();
}
