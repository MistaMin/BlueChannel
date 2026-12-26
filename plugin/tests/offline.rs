//! The render policy of the release (docs/OFFLINE_RENDER.md): playback and
//! realtime export use the playback oversampling; an offline render uses the
//! Offline setting when it is not "Same as playback", on a bank of its own
//! that starts from the same state at every bounce.

use blue_channel::{BlueChannel, HqStatus};
use openplugin::prelude::*;

fn tone(block: usize) -> Vec<Vec<f32>> {
    let ch: Vec<f32> = (0..256).map(|i| 0.5 * (std::f32::consts::TAU * 5000.0 * (block * 256 + i) as f32 / 48_000.0).sin()).collect();
    vec![ch.clone(), ch]
}

fn render(p: &mut BlueChannel, blocks: usize) -> Vec<f32> {
    (0..blocks)
        .flat_map(|b| {
            let mut io = tone(b);
            p.process(&mut ChannelsMut::new(&mut io), 256);
            io.swap_remove(0)
        })
        .collect()
}

fn plugin(playback: f32, offline_setting: f32) -> BlueChannel {
    let mut p = BlueChannel::default();
    p.set_param("oversampling", playback);
    p.set_param("offlineos", offline_setting);
    p.set_param("micgain", 6.0); // enough gain for the oversampling factor to matter
    p.prepare(48_000.0, 256, 2);
    p.reset();
    p
}

#[test]
fn an_offline_render_uses_the_offline_factor_on_its_own_bank() {
    // Playback at 1x, offline at 8x.
    let mut p = plugin(0.0, 4.0);
    let live = render(&mut p, 8);
    assert_eq!((p.telemetry().active_factor, p.telemetry().rendering), (1, 0));
    p.set_offline(true);
    let bounce = render(&mut p, 8);
    assert_eq!((p.telemetry().active_factor, p.telemetry().rendering), (8, 1));
    assert!(live != bounce);
    // A second bounce starts from the same state: the same samples.
    p.set_offline(false);
    render(&mut p, 3);
    p.set_offline(true);
    assert!(render(&mut p, 8) == bounce, "a second bounce differs from the first");
}

#[test]
fn same_as_playback_renders_offline_exactly_as_it_plays() {
    let mut a = plugin(1.0, 0.0);
    let mut b = plugin(1.0, 0.0);
    b.set_offline(true);
    assert!(render(&mut a, 8) == render(&mut b, 8));
    assert_eq!((b.telemetry().active_factor, b.telemetry().rendering), (2, 0));
}

/// HQ Mode asks for the component solver. A build without it, or without its library, renders at the best quality it
/// has, Standard at 16x: the same samples, from the first one on, as with 16x chosen under
/// Offline, whatever the Playback and Offline settings are.
#[test]
fn without_the_solver_an_hq_render_is_the_standard_engine_at_16x() {
    if BlueChannel::hq_available() {
        return;
    }
    for playback in 0..5 {
        let mut best = plugin(playback as f32, 5.0);
        best.set_offline(true);
        let want = render(&mut best, 8);
        assert!(want.iter().any(|s| s.abs() > 0.1));
        for offline_setting in [0.0, 1.0, 3.0] {
            let mut p = plugin(playback as f32, offline_setting);
            p.set_param("hq", 1.0);
            p.set_offline(true);
            assert!(render(&mut p, 8) == want, "playback {playback}, offline {offline_setting}");
            assert_eq!((p.telemetry().active_factor, p.hq_status().0), (16, HqStatus::Unavailable));
            assert_eq!(p.latency(), best.latency());
        }
    }
}

/// The choice is the project's: a build without the solver keeps it, plays as it does with HQ
/// off, and goes back to the Offline setting when HQ is turned off.
#[test]
fn without_the_solver_the_hq_choice_stays_in_the_project() {
    if BlueChannel::hq_available() {
        return;
    }
    let mut saved = plugin(1.0, 2.0);
    saved.set_param("hq", 1.0);
    let state = saved.save_state().unwrap();
    let mut p = BlueChannel::default();
    assert!(p.load_state(&state));
    p.prepare(48_000.0, 256, 2);
    p.reset();
    let mut standard = plugin(1.0, 2.0);
    assert!(render(&mut p, 8) == render(&mut standard, 8), "HQ changed the playback");
    p.set_offline(true);
    let hq = render(&mut p, 8);
    assert!(hq.iter().any(|s| s.abs() > 0.1), "the render is silent");
    assert_eq!((p.param("hq"), p.param("offlineos")), (Some(1.0), Some(2.0)));
    assert_eq!(p.save_state().unwrap(), state);
    p.set_param("hq", 0.0);
    render(&mut p, 1);
    assert_eq!(p.telemetry().active_factor, 2);
}
