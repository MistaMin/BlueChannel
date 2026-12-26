//! HQ Mode: the offline component solver. With the `hq` feature the solver is
//! in the build (`cargo test --features hq --test hq`, which needs a shared
//! ngspice library). What a build without it renders is in tests/offline.rs.

use blue_channel::{BlueChannel, HqStatus};
use openplugin::prelude::*;

const RATE: f32 = 48_000.0;
const BLOCK: usize = 64;

fn sine(block: usize, channels: usize) -> Vec<Vec<f32>> {
    let channel: Vec<f32> = (0..BLOCK).map(|i| 0.1 * (std::f32::consts::TAU * 1000.0 * (block * BLOCK + i) as f32 / RATE).sin()).collect();
    vec![channel; channels]
}

/// Render `blocks` blocks and return the left channel.
fn render(plugin: &mut Fixture, blocks: usize) -> Vec<f32> {
    let mut out = Vec::new();
    for block in 0..blocks {
        let mut io = sine(block, plugin.channels);
        plugin.plugin.process(&mut ChannelsMut::new(&mut io), BLOCK);
        out.extend_from_slice(&io[0]);
    }
    out
}

#[cfg(feature = "hq")]
fn rms(x: &[f32]) -> f32 {
    (x.iter().map(|s| s * s).sum::<f32>() / x.len() as f32).sqrt()
}

struct Fixture {
    plugin: BlueChannel,
    channels: usize,
}

impl Fixture {
    fn hq_status(&mut self) -> (HqStatus, String) {
        self.plugin.hq_status()
    }
}

fn plugin(hq: bool, offline: bool, channels: usize) -> Fixture {
    let mut p = BlueChannel::default();
    p.set_param("hq", f32::from(u8::from(hq)));
    p.prepare(RATE, BLOCK, channels);
    p.set_offline(offline);
    p.reset();
    Fixture { plugin: p, channels }
}

#[test]
fn hq_arms_in_real_time_and_plays_the_standard_engine() {
    let mut standard = plugin(false, false, 2);
    let mut armed = plugin(true, false, 2);
    let (a, b) = (render(&mut standard, 8), render(&mut armed, 8));
    assert_eq!(a, b, "HQ changes nothing until the host renders offline");
    assert_eq!(standard.hq_status().0, HqStatus::Idle);
    assert_eq!(armed.hq_status().0, if BlueChannel::hq_available() { HqStatus::Armed } else { HqStatus::Unavailable });
}

#[cfg(feature = "hq")]
#[test]
fn an_offline_hq_render_solves_the_circuit_and_agrees_with_the_standard_engine() {
    assert!(BlueChannel::hq_available());
    let blocks = 6; // 8 ms: the solver takes about a second per millisecond
    let mut standard = plugin(false, true, 1);
    let mut hq = plugin(true, true, 1);
    let reference = render(&mut standard, blocks);
    let solved = render(&mut hq, blocks);
    let (status, error) = hq.hq_status();
    assert_eq!(status, HqStatus::Solving, "{error}");
    assert!(solved.iter().all(|s| s.is_finite()));
    // The same circuit by two methods: the level at 1 kHz agrees within a decibel
    // once both have settled (docs/HQ_MODE.md gives the measured differences).
    let settled = blocks * BLOCK / 2;
    let (a, b) = (rms(&reference[settled..]), rms(&solved[settled..]));
    let difference = 20.0 * (b / a).log10();
    println!("standard {a:.5}, HQ {b:.5}: {difference:+.2} dB");
    assert!(a > 0.01 && difference.abs() < 1.0, "standard {a}, HQ {b}");
}

/// Two channels are two solves: each is, sample for sample, the one-channel solve of its input.
#[cfg(feature = "hq")]
#[test]
fn a_stereo_solve_is_the_solve_of_each_channel() {
    const FRAMES: usize = 16; // a solve is slow, and any difference shows from the start
    let solve = |inputs: &[f32]| {
        let mut hq = plugin(true, true, inputs.len());
        let tone = sine(0, 1).remove(0);
        let mut io: Vec<Vec<f32>> = inputs.iter().map(|gain| tone[..FRAMES].iter().map(|s| s * gain).collect()).collect();
        hq.plugin.process(&mut ChannelsMut::new(&mut io), FRAMES);
        let (status, error) = hq.hq_status();
        assert_eq!(status, HqStatus::Solving, "{error}");
        io
    };
    let stereo = solve(&[1.0, -0.5]);
    assert!(rms(&stereo[0]) > 1e-3 && stereo[0] != stereo[1]);
    assert!(stereo[0] == solve(&[1.0])[0], "left");
    assert!(stereo[1] == solve(&[-0.5])[0], "right");
}

/// What Standard renders offline at 16x, the best quality there is without the solver.
#[cfg(feature = "hq")]
fn standard_at_16x(channels: usize) -> Fixture {
    let mut p = plugin(false, true, channels);
    p.plugin.set_param("offlineos", 5.0);
    p
}

/// A solve that fails is replaced by Standard at 16x and says so, until the next offline pass
/// (docs/HQ_MODE.md). A compressor that is linked across two channels is such a failure: the
/// channels are solved apart, and that one needs both at once.
#[cfg(feature = "hq")]
#[test]
fn a_failed_solve_renders_standard_at_16x_and_reports_it() {
    let mut hq = plugin(true, true, 2);
    let mut standard = standard_at_16x(2);
    for p in [&mut hq, &mut standard] {
        assert!(p.plugin.set_param("compin", 1.0));
    }
    let out = render(&mut hq, 8);
    let (status, error) = hq.hq_status();
    assert_eq!(status, HqStatus::Failed);
    assert!(error.contains("linked"), "{error}");
    assert_eq!(hq.plugin.telemetry().active_factor, 16);
    assert!(rms(&out) > 0.01);
    assert!(out == render(&mut standard, 8));
    // The host is back in real time: the notice stays, through a reset too, until HQ is turned off.
    hq.plugin.set_offline(false);
    hq.plugin.reset();
    render(&mut hq, 2);
    assert_eq!(hq.hq_status().0, HqStatus::Failed);
    hq.plugin.set_param("hq", 0.0);
    render(&mut hq, 1);
    assert_eq!(hq.hq_status().0, HqStatus::Idle);
}

/// A solve that fails in mid-render (here on a click far over full scale) hands over to Standard
/// at 16x at the start of that block. Standard has followed the solve, so what comes from there
/// on is what a Standard render of the whole has there.
#[cfg(feature = "hq")]
#[test]
fn a_solve_that_fails_in_mid_render_goes_on_with_standard_at_16x() {
    let mut hq = plugin(true, true, 1);
    let mut standard = standard_at_16x(1);
    for block in 0..6 {
        let mut io = sine(block, 1);
        if block == 2 {
            io[0][BLOCK / 2] = 1.0e3;
        }
        let mut reference = io.clone();
        hq.plugin.process(&mut ChannelsMut::new(&mut io), BLOCK);
        standard.plugin.process(&mut ChannelsMut::new(&mut reference), BLOCK);
        assert!(io[0].iter().all(|s| s.is_finite()));
        assert_eq!(hq.hq_status().0, if block < 2 { HqStatus::Solving } else { HqStatus::Failed }, "block {block}");
        assert_eq!(io == reference, block >= 2, "block {block}");
    }
}
