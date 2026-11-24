// Sound effects, synthesized at startup: a card's snap as it lands, the
// tick of a deal, a flip, a soft refusal, chimes for a finished run and a
// fanfare for a win.
import std;
import os;
import math;
import audio;

let RATE = 48000;

var sound_on = false;
var volume = 0.8;
var snd_place = audio::Sound { 0 };
var snd_deal = audio::Sound { 0 };
var snd_flip = audio::Sound { 0 };
var snd_nope = audio::Sound { 0 };
var snd_chime = audio::Sound { 0 };
var snd_win = audio::Sound { 0 };
var snd_click = audio::Sound { 0 };
var snd_hint = audio::Sound { 0 };
var noise = rng { 0xC0FFEE };

fn noise1() -> f64 { rand_flt(noise) * 2 - 1 }

// A short burst of filtered noise over a low knock: a card put down on felt.
fn make_snap(seconds: f64, bright: f64, knock: f64, gain: f64) -> audio::Sound {
    var pcm: f32[>..] = [];
    let n = (seconds * RATE) as i64;
    var lp = 0.0;
    var lp2 = 0.0;
    for i in n {
        let t = i / (RATE as f64);
        let env = exp(-t * 90) * (1 - exp(-t * 4000));
        lp += (noise1() - lp) * bright;
        lp2 += (lp - lp2) * bright;
        let body = sin(TAU * 140 * t) * exp(-t * 60) * knock;
        pcm.push(clamp((lp2 * 2.2 * env + body) * gain, -1.0, 1.0) as f32);
    }
    audio::create_sound(pcm)
}

// Struck bell-like tones, one after another: freqs at `step` seconds apart.
fn make_bells(freqs: const f64[:], step: f64, ring: f64, gain: f64) -> audio::Sound {
    var pcm: f32[>..] = [];
    let total = step * freqs.len + ring;
    let n = (total * RATE) as i64;
    for i in n {
        let t = i / (RATE as f64);
        var v = 0.0;
        for f, k in freqs {
            let s = t - k * step;
            if s < 0 { continue; }
            let env = exp(-s * (3.2 / ring) * 3) * min(s * 400, 1.0);
            v += (sin(TAU * f * s) + 0.35 * sin(TAU * f * 2.0 * s) * exp(-s * 6) + 0.12 * sin(TAU * f * 3.01 * s) * exp(-s * 9)) * env;
        }
        pcm.push(clamp(v * gain, -1.0, 1.0) as f32);
    }
    audio::create_sound(pcm)
}

fn make_nope() -> audio::Sound {
    var pcm: f32[>..] = [];
    let n = (0.22 * RATE) as i64;
    for i in n {
        let t = i / (RATE as f64);
        let f = if t < 0.09 { 220.0 } else { 175.0 };
        let s = if t < 0.09 { t } else { t - 0.09 };
        let env = exp(-s * 22) * min(s * 300, 1.0);
        let v = (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2 * t)) * env * 0.22;
        pcm.push(v as f32);
    }
    audio::create_sound(pcm)
}

fn init_sfx() {
    sound_on = audio::open();
    if sound_on { make_sounds(); } else { write_stderr(str("audio: ", audio::error(), " (playing without sound)\n")); }
}

fn make_sounds() {
    snd_place = make_snap(0.09, 0.35, 0.35, 0.55);
    snd_deal = make_snap(0.06, 0.55, 0.12, 0.35);
    snd_flip = make_snap(0.05, 0.75, 0.0, 0.3);
    snd_click = make_snap(0.03, 0.8, 0.0, 0.25);
    snd_nope = make_nope();
    // C major: a rising chime for a run, a longer arpeggio for a win.
    snd_chime = make_bells([523.25, 659.25, 783.99, 1046.5], 0.07, 0.9, 0.16);
    snd_win = make_bells([392.0, 523.25, 659.25, 783.99, 1046.5, 1318.5, 1568.0, 2093.0], 0.11, 1.6, 0.13);
    snd_hint = make_bells([880.0, 1318.5], 0.08, 0.5, 0.10);
}

var enabled = true;

fn play(s: audio::Sound, vol: f64 = 1.0, pitch: f64 = 1.0, pan: f64 = 0.0) {
    if !sound_on || !enabled || s.id == 0 { return; }
    audio::play(s, clamp(vol * volume, 0.0, 1.0) as f32, clamp(pan, -1.0, 1.0) as f32, clamp(pitch, 0.125, 8.0) as f32);
}

fn play_varied(s: audio::Sound, vol: f64 = 1.0, pan: f64 = 0.0) {
    play(s, vol * (0.85 + 0.15 * rand_flt(noise)), 0.92 + 0.16 * rand_flt(noise), pan);
}
