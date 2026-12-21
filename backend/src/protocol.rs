//! Bounded NDJSON framing. No input or peer error text is ever logged.
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::io::{AsyncBufRead, AsyncBufReadExt};
use tokio::sync::mpsc;
pub const LIMIT: usize = 1024 * 1024;
pub const PARAM_LIMIT: usize = 64 * 1024;

// Count compact JSON bytes without retaining another copy of request secrets.
pub fn valid_params(params: &Value) -> bool {
    struct Budget(usize);
    impl std::io::Write for Budget {
        fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
            self.0 = self
                .0
                .checked_sub(buf.len())
                .ok_or(std::io::ErrorKind::InvalidData)?;
            Ok(buf.len())
        }
        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }
    serde_json::to_writer(Budget(PARAM_LIMIT), params).is_ok()
}
pub type Output = mpsc::Sender<Value>;
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub v: u8,
    pub id: u64,
    pub method: String,
    #[serde(default)]
    pub params: Value,
}
pub async fn frame<R: AsyncBufRead + Unpin>(r: &mut R) -> Result<Option<Vec<u8>>, &'static str> {
    let mut line = Vec::new();
    loop {
        let buf = r.fill_buf().await.map_err(|_| "input_unavailable")?;
        if buf.is_empty() {
            return if line.is_empty() {
                Ok(None)
            } else {
                Err("truncated_frame")
            };
        }
        let count = buf
            .iter()
            .position(|b| *b == b'\n')
            .map(|i| i + 1)
            .unwrap_or(buf.len());
        if line.len() + count > LIMIT {
            return Err("frame_too_large");
        }
        let done = buf[count - 1] == b'\n';
        line.extend_from_slice(&buf[..count]);
        r.consume(count);
        if done {
            return Ok(Some(line));
        }
    }
}
pub async fn emit(out: &Output, value: Value) -> Result<(), ()> {
    // A blocked consumer cannot retain unbounded tasks or state.
    tokio::time::timeout(std::time::Duration::from_secs(5), out.send(value))
        .await
        .map_err(|_| ())?
        .map_err(|_| ())
}
pub async fn state(out: &Output, subsystem: &str, data: Value) -> Result<(), ()> {
    let mut frame = json!({"v":1,"type":"state","subsystem":subsystem});
    frame["data"] = data;
    emit(out, frame).await
}
pub async fn status(out: &Output, subsystem: &str, ready: bool) -> Result<(), ()> {
    emit(out, if ready {json!({"v":1,"type":"ready","subsystem":subsystem})}
        else {json!({"v":1,"type":"error","subsystem":subsystem,"code":"unavailable","message":"Service unavailable; reconnecting"})}).await
}
#[cfg(test)]
mod tests {
    use super::*;
    #[tokio::test]
    async fn json_byte_limits_include_escaping_and_frame_newline() {
        for (text, width) in [
            ("x", 1),
            ("é", 2),
            ("界", 3),
            ("💡", 4),
            ("\n", 2),
            ("\0", 6),
            ("\"", 2),
        ] {
            let length = PARAM_LIMIT - 2;
            let value = text.repeat(length / width) + &"x".repeat(length % width);
            assert!(valid_params(&json!(value)));
            assert!(!valid_params(&json!(value + "x")));
        }
        let mut exact = vec![b'a'; LIMIT - 1];
        exact.push(b'\n');
        assert_eq!(
            frame(&mut exact.as_slice()).await.unwrap().unwrap().len(),
            LIMIT
        );
        exact.insert(0, b'a');
        assert_eq!(frame(&mut exact.as_slice()).await, Err("frame_too_large"));
    }
    #[tokio::test]
    async fn outbound_frames_move_the_owned_payload() {
        let (out, mut frames) = mpsc::channel(1);
        for response in [false, true] {
            let data = json!({"items":["x".repeat(64 * 1024)]});
            let original = data["items"][0].as_str().unwrap().as_ptr();
            if response {
                crate::runtime::reply(&out, 7, Ok(data)).await;
            } else {
                state(&out, "network", data).await.unwrap();
            }
            let frame = frames.recv().await.unwrap();
            assert_eq!(frame["type"], if response { "response" } else { "state" });
            assert_eq!(
                frame["data"]["items"][0].as_str().unwrap().as_ptr(),
                original
            );
        }
    }

    #[tokio::test]
    async fn partial_and_eof() {
        use tokio::io::AsyncWriteExt;
        let (mut tx, rx) = tokio::io::duplex(8);
        let send = async {
            tx.write_all(b"{\"v\":1}\nsecond\n").await.unwrap();
        };
        let receive = async {
            let mut r = tokio::io::BufReader::new(rx);
            assert_eq!(frame(&mut r).await.unwrap().unwrap(), b"{\"v\":1}\n");
            assert_eq!(frame(&mut r).await.unwrap().unwrap(), b"second\n");
        };
        tokio::join!(send, receive);
        assert_eq!(frame(&mut &b"partial"[..]).await, Err("truncated_frame"));
        assert_eq!(frame(&mut &b""[..]).await, Ok(None));
    }
    #[tokio::test]
    async fn oversize_and_malformed() {
        assert_eq!(
            frame(&mut vec![b'a'; LIMIT + 1].as_slice()).await,
            Err("frame_too_large")
        );
        for bad in [
            "{}",
            "null",
            "{\"v\":1,\"id\":-1,\"method\":\"ping\"}",
            "{\"v\":1,\"id\":1,\"method\":\"ping\",\"secret\":\"x\"}",
        ] {
            assert!(serde_json::from_str::<Request>(bad).is_err());
        }
    }
}
