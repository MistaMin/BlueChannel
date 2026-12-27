//! ST-9: host behaviour the conformance kit does not drive.

use blue_channel::BlueChannel;
use openplugin::prelude::*;

fn stereo(frames: usize, value: f32) -> Vec<Vec<f32>> {
    vec![vec![value; frames]; 2]
}

fn run(plugin: &mut BlueChannel, buffers: &mut [Vec<f32>], frames: usize) {
    let mut io: Vec<&mut [f32]> = buffers.iter_mut().map(|c| c.as_mut_slice()).collect();
    plugin.process(&mut io, frames);
}

fn finite(buffers: &[Vec<f32>]) -> bool {
    buffers.iter().flatten().all(|s| s.is_finite())
}

#[test]
fn process_before_prepare_is_defined() {
    let mut plugin = BlueChannel::default();
    let mut buffers = stereo(64, 0.5);
    run(&mut plugin, &mut buffers, 64);
    assert!(finite(&buffers));
}

#[test]
fn a_rate_change_without_a_reset_keeps_working() {
    let mut plugin = BlueChannel::default();
    plugin.prepare(44100.0, 512, 2);
    run(&mut plugin, &mut stereo(512, 0.25), 512);
    plugin.prepare(96000.0, 512, 2); // a device switch: no reset in between
    for _ in 0..200 {
        let mut buffers = stereo(512, 0.25);
        run(&mut plugin, &mut buffers, 512);
        assert!(finite(&buffers));
    }
}

#[test]
fn every_frame_count_up_to_the_buffer_length_works() {
    let mut plugin = BlueChannel::default();
    plugin.prepare(48000.0, 512, 2);
    for frames in [1usize, 2, 3, 7, 64, 333, 511, 512] {
        let mut buffers = stereo(512, 0.1);
        run(&mut plugin, &mut buffers, frames);
        assert!(finite(&buffers), "frames = {frames}");
    }
}

/// 1.0.0 and 1.1.0 overflowed here: the default Mic input, a loud low tone, after one to three seconds.
#[test]
fn a_loud_low_tone_into_the_mic_input_stays_finite() {
    for (oversampling, hz) in [(1.0, 20.0), (4.0, 20.0), (4.0, 100.0)] {
        let mut plugin = BlueChannel::default();
        plugin.prepare(48000.0, 512, 2);
        plugin.set_param("oversampling", oversampling);
        let mut n = 0usize;
        for _ in 0..(48000 * 4 / 512) {
            let tone: Vec<f32> = (n..n + 512).map(|k| (std::f64::consts::TAU * hz * k as f64 / 48000.0).sin() as f32).collect();
            n += 512;
            let mut buffers = vec![tone.clone(), tone];
            run(&mut plugin, &mut buffers, 512);
            assert!(finite(&buffers), "oversampling {oversampling}, {hz} Hz, sample {n}");
        }
    }
}

/// `blocks` blocks of a 5 kHz tone, the left channel.
fn tone(plugin: &mut BlueChannel, blocks: usize) -> Vec<f32> {
    let mut out = Vec::new();
    for b in 0..blocks {
        let ch: Vec<f32> = (0..256).map(|i| 0.5 * (std::f32::consts::TAU * 5000.0 * (b * 256 + i) as f32 / 48_000.0).sin()).collect();
        let mut buffers = vec![ch.clone(), ch];
        run(plugin, &mut buffers, 256);
        out.append(&mut buffers[0]);
    }
    out
}

/// Oversampling set before the start (a loaded project) or between the start and the first block (some
/// formats) is not a change while playing: the first samples come at full level, in playback and offline.
#[test]
fn the_oversampling_a_start_finds_does_not_fade_in() {
    for playback in 0..=4 {
        for (before, reset, offline) in [(true, true, false), (true, false, true), (false, true, false), (false, false, true)] {
            let mut plugin = BlueChannel::default();
            if before {
                plugin.set_param("oversampling", playback as f32);
            }
            plugin.prepare(48_000.0, 256, 2);
            plugin.set_param("oversampling", playback as f32);
            plugin.set_offline(offline);
            if reset {
                plugin.reset();
            }
            let first = tone(&mut plugin, 4);
            assert_eq!(plugin.telemetry().active_factor, 1 << playback);
            plugin.reset(); // the engine runs at this factor by now: the same pass again is the reference
            assert!(first == tone(&mut plugin, 4), "{}x, set before the start: {before}, reset: {reset}, offline: {offline}", 1 << playback);
        }
    }
}

/// While it plays, a change of the oversampling still fades in.
#[test]
fn an_oversampling_change_while_playing_fades_in() {
    let mut plugin = BlueChannel::default();
    plugin.prepare(48_000.0, 256, 2);
    tone(&mut plugin, 8);
    plugin.set_param("oversampling", 3.0);
    let block = tone(&mut plugin, 1);
    let peak = |x: &[f32]| x.iter().fold(0.0f32, |m, v| m.max(v.abs()));
    assert!(peak(&block[..32]) < 0.15 * peak(&block[200..]), "{} {}", peak(&block[..32]), peak(&block[200..]));
}
