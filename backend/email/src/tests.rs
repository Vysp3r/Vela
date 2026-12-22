use super::*;
use imap::{Snapshot, backoff, wire_folder};

fn sample() -> Value {
    json!({"id":"fixture","address":"a@example.invalid","name":"Example","username":"a",
        "host":"localhost","port":993,"folders":["INBOX"],"startTls":false,"webmail":""})
}
#[test]
fn account_validation() {
    let a: Account = serde_json::from_value(sample()).unwrap();
    assert!(a.valid());
    for (field, value) in [
        ("host", json!("")),
        ("webmail", json!("file:///tmp")),
        ("folders", json!(["A", "A"])),
        ("username", json!("a\r\nb")),
    ] {
        let mut v = sample();
        v[field] = value;
        assert!(!serde_json::from_value::<Account>(v).unwrap().valid());
    }
    assert_eq!(wire_folder("Hôtel & News"), "H&APQ-tel &- News");
}
#[test]
fn silent_start_reconnect_and_uid_reset() {
    let mut state = Snapshot::default();
    for (epoch, next, unread, expected) in [
        (1, 8, vec![2], 0),
        (1, 8, vec![2, 7], 0),
        (1, 10, vec![8, 9], 2),
        (1, 10, vec![], 0),
        (1, 10, vec![9], 0),
        (2, 4, vec![1, 2, 3], 0),
        (2, 5, vec![4], 1),
    ] {
        assert_eq!(
            state.advance(epoch, Some(next), &unread.into_iter().collect()),
            expected
        );
    }
}
#[test]
fn retries_are_bounded() {
    for i in 0..32 {
        let delay = backoff(i).as_secs_f64();
        let base = 2u64.pow(i.min(8)) as f64;
        assert!((base..=base * 1.25).contains(&delay));
    }
}
