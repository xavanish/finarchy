use super::*;
fn record() -> Record {
    Record {
        server: "http://example.invalid".into(),
        user_id: "user".into(),
        id: "a".repeat(32),
        item_id: "abc".into(),
        media_source_id: "source".into(),
        runtime_ticks: 1_000_000_000,
        sample: Sample {
            position_ms: 12_345,
            ..Sample::default()
        },
        initialized: true,
        started: true,
        stopped: false,
        failed: false,
        ended: false,
        last_progress_ticks: None,
        transcoded: false,
        cleanup_only: false,
    }
}
#[test]
fn legacy_checkpoint_rate_defaults_to_normal() {
    let mut value = serde_json::to_value(record()).unwrap();
    value["sample"].as_object_mut().unwrap().remove("rate");
    let r: Record = serde_json::from_value(value).unwrap();
    assert_eq!(body(&r)["PlaybackRate"], 1.0);
}
#[test]
fn ticks_preserve_milliseconds_and_completion_survives_qt_reset() {
    let mut r = record();
    assert_eq!(body(&r)["PositionTicks"], 123_450_000);
    r.sample.position_ms = 0;
    r.ended = true;
    assert_eq!(body(&r)["PositionTicks"], 1_000_000_000);
    r.ended = false;
    r.failed = true;
    r.sample.position_ms = 30_000;
    assert_eq!(body(&r)["PositionTicks"], 300_000_000);
}
#[test]
fn playback_samples_are_strictly_bounded() {
    let v = json!({"positionMs":12345,"durationMs":100000,"paused":true,"muted":false,"volume":80,"canSeek":true,"subtitleIndex":-1});
    assert_eq!(Sample::parse(&v).unwrap().position_ms, 12345);
    for (key, value) in [
        ("positionMs", json!(-1)),
        ("volume", json!(101)),
        ("paused", json!("true")),
        ("subtitleIndex", json!(-2)),
    ] {
        let mut bad = v.clone();
        bad[key] = value;
        assert!(Sample::parse(&bad).is_err());
    }
}
#[test]
fn journal_identity_never_contains_url_credentials() {
    assert_eq!(
        public_server("https://user:secret@example.invalid/jellyfin/?api_key=secret#secret"),
        "https://example.invalid/jellyfin"
    );
}
#[test]
fn playback_sessions_are_unique_and_opaque() {
    let a = session_id().unwrap();
    let b = session_id().unwrap();
    assert_eq!(a.len(), 32);
    assert!(a.bytes().all(|b| b.is_ascii_hexdigit()));
    assert_ne!(a, b);
}
