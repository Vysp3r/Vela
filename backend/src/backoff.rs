use std::time::Duration;
/// Failure-only exponential retry, with the original supervisor's stable reset.
#[derive(Default)]
pub struct Backoff {
    failures: u8,
}
impl Backoff {
    pub fn failed(&mut self, uptime: Duration) -> Duration {
        if uptime >= Duration::from_secs(60) {
            self.failures = 0;
        }
        let delay = (1u64 << self.failures).min(30);
        self.failures = (self.failures + 1).min(5);
        Duration::from_secs(delay)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reconnect_is_capped_and_stable_connections_reset() {
        let mut backoff = Backoff::default();
        for expected in [1, 2, 4, 8, 16, 30, 30, 30] {
            assert_eq!(
                backoff.failed(Duration::ZERO),
                Duration::from_secs(expected)
            );
        }
        assert_eq!(
            backoff.failed(Duration::from_secs(60)),
            Duration::from_secs(1)
        );
        assert_eq!(
            backoff.failed(Duration::from_secs(59)),
            Duration::from_secs(2)
        );
    }
}
