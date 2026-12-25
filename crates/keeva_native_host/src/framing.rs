//! Chrome Native Messaging 4-byte little-endian framing helpers.

use std::io::{Read, Write};

use keeva_platform::FileError;
use zeroize::Zeroizing;

use crate::protocol::MAX_FRAME_SIZE;

pub fn encode_frame(payload: &[u8]) -> Result<Zeroizing<Vec<u8>>, FileError> {
    if payload.len() > MAX_FRAME_SIZE {
        return Err(FileError::TooLarge);
    }
    let len = u32::try_from(payload.len()).map_err(|_| FileError::TooLarge)?;
    let mut frame = Zeroizing::new(Vec::with_capacity(4 + payload.len()));
    frame.extend_from_slice(&len.to_le_bytes());
    frame.extend_from_slice(payload);
    Ok(frame)
}

pub fn read_frame(reader: &mut impl Read) -> Result<Option<Zeroizing<Vec<u8>>>, FileError> {
    let mut header = [0u8; 4];
    let mut offset = 0usize;
    while offset < header.len() {
        match reader.read(&mut header[offset..]) {
            Ok(0) => {
                if offset == 0 {
                    return Ok(None);
                }
                return Err(FileError::Io);
            }
            Ok(n) => offset += n,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(FileError::Io),
        }
    }
    let count = u32::from_le_bytes(header) as usize;
    if count > MAX_FRAME_SIZE {
        return Err(FileError::TooLarge);
    }
    let mut payload = Zeroizing::new(vec![0u8; count]);
    let mut body_offset = 0usize;
    while body_offset < count {
        match reader.read(&mut payload[body_offset..]) {
            Ok(0) => return Err(FileError::Io),
            Ok(n) => body_offset += n,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(FileError::Io),
        }
    }
    Ok(Some(payload))
}

pub fn write_frame(writer: &mut impl Write, payload: &[u8]) -> Result<(), FileError> {
    let frame = encode_frame(payload)?;
    let mut offset = 0usize;
    while offset < frame.len() {
        match writer.write(&frame[offset..]) {
            Ok(0) => return Err(FileError::Io),
            Ok(n) => offset += n,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(FileError::Io),
        }
    }
    loop {
        match writer.flush() {
            Ok(()) => return Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(FileError::Io),
        }
    }
}

/// Writes an entire length-prefixed frame over a Unix fd within one total-frame deadline.
#[cfg(unix)]
pub fn write_frame_fd_deadline(
    fd: libc::c_int,
    payload: &[u8],
    timeout_ms: u64,
    is_closed: impl Fn() -> bool,
) -> Result<(), FileError> {
    use std::time::{Duration, Instant};

    let frame = encode_frame(payload)?;
    let deadline = Instant::now() + Duration::from_millis(timeout_ms);
    let mut offset = 0usize;
    while offset < frame.len() {
        if is_closed() {
            return Err(FileError::NotFound);
        }
        let now = Instant::now();
        if now >= deadline {
            return Err(FileError::Io);
        }
        let wait_ms = deadline
            .duration_since(now)
            .as_millis()
            .clamp(1, i32::MAX as u128) as libc::c_int;
        let mut pfd = libc::pollfd {
            fd,
            events: libc::POLLOUT,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, wait_ms) };
        if rc < 0 {
            let err = std::io::Error::last_os_error().raw_os_error().unwrap_or(0);
            if err == libc::EINTR {
                continue;
            }
            return Err(FileError::Io);
        }
        if rc == 0 {
            return Err(FileError::Io);
        }
        if (pfd.revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL)) != 0 {
            return Err(FileError::Io);
        }
        let n = unsafe {
            libc::write(
                fd,
                frame[offset..].as_ptr().cast::<libc::c_void>(),
                frame.len() - offset,
            )
        };
        if n > 0 {
            offset += n as usize;
        } else if n == 0 {
            return Err(FileError::Io);
        } else {
            let err = std::io::Error::last_os_error().raw_os_error().unwrap_or(0);
            if err == libc::EINTR || err == libc::EAGAIN || err == libc::EWOULDBLOCK {
                continue;
            }
            return Err(FileError::Io);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn framing_preserves_boundaries_and_rejects_truncation_and_oversize() {
        let mut cursor = Cursor::new(vec![2, 0, 0, 0, 0, 255, 1, 0, 0, 0, 17]);
        assert_eq!(
            read_frame(&mut cursor).unwrap().unwrap().as_slice(),
            &[0, 255]
        );
        assert_eq!(read_frame(&mut cursor).unwrap().unwrap().as_slice(), &[17]);
        assert!(read_frame(&mut cursor).unwrap().is_none());

        for bad in [&[1u8, 0][..], &[2, 0, 0, 0][..], &[2, 0, 0, 0, 7][..]] {
            let mut bad_cursor = Cursor::new(bad);
            assert_eq!(read_frame(&mut bad_cursor), Err(FileError::Io));
        }

        let mut oversize_hdr = Cursor::new(vec![1u8, 128, 1, 0]);
        assert_eq!(read_frame(&mut oversize_hdr), Err(FileError::TooLarge));

        let big = vec![0xABu8; MAX_FRAME_SIZE + 1];
        assert_eq!(encode_frame(&big).unwrap_err(), FileError::TooLarge);

        let max_payload: Vec<u8> = (0..MAX_FRAME_SIZE).map(|i| (i & 0xFF) as u8).collect();
        let mut wire = Vec::new();
        write_frame(&mut wire, &max_payload).unwrap();
        let mut rd = Cursor::new(wire);
        assert_eq!(
            read_frame(&mut rd).unwrap().unwrap().as_slice(),
            max_payload.as_slice()
        );
    }

    #[cfg(unix)]
    #[test]
    fn write_frame_fd_deadline_round_trips_and_times_out_when_closed() {
        let mut fds = [0 as libc::c_int; 2];
        assert_eq!(
            unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, fds.as_mut_ptr()) },
            0
        );
        write_frame_fd_deadline(fds[0], b"hello", 500, || false).unwrap();
        let mut rd = unsafe {
            use std::os::unix::io::FromRawFd;
            std::fs::File::from_raw_fd(fds[1])
        };
        assert_eq!(read_frame(&mut rd).unwrap().unwrap().as_slice(), b"hello");
        assert_eq!(
            write_frame_fd_deadline(fds[0], b"ignored", 500, || true),
            Err(FileError::NotFound)
        );
        unsafe { libc::close(fds[0]) };
    }

    #[derive(Clone, Default)]
    struct SharedBuf(std::sync::Arc<std::sync::Mutex<Vec<u8>>>);

    impl Write for SharedBuf {
        fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
            self.0.lock().unwrap().extend_from_slice(buf);
            Ok(buf.len())
        }

        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }

    #[test]
    fn write_frame_flushes_line_and_buf_writers_before_drop() {
        let payload = br#"{"v":1,"kind":"hostStatus","reason":"ready"}"#;
        let expected = encode_frame(payload).unwrap();

        let line_sink = SharedBuf::default();
        let mut line_writer = std::io::LineWriter::new(line_sink.clone());
        write_frame(&mut line_writer, payload).unwrap();
        assert_eq!(*line_sink.0.lock().unwrap(), expected.as_slice());

        let buf_sink = SharedBuf::default();
        let mut buf_writer = std::io::BufWriter::new(buf_sink.clone());
        write_frame(&mut buf_writer, payload).unwrap();
        assert_eq!(*buf_sink.0.lock().unwrap(), expected.as_slice());
    }

    #[test]
    fn write_frame_retries_interrupted_flush_and_maps_flush_error() {
        struct FlakyFlush {
            written: Vec<u8>,
            failures: std::collections::VecDeque<std::io::ErrorKind>,
        }

        impl Write for FlakyFlush {
            fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
                self.written.extend_from_slice(buf);
                Ok(buf.len())
            }

            fn flush(&mut self) -> std::io::Result<()> {
                match self.failures.pop_front() {
                    Some(kind) => Err(std::io::Error::from(kind)),
                    None => Ok(()),
                }
            }
        }

        let mut retry_writer = FlakyFlush {
            written: Vec::new(),
            failures: std::collections::VecDeque::from([std::io::ErrorKind::Interrupted]),
        };
        write_frame(&mut retry_writer, b"ok").unwrap();
        assert!(retry_writer.failures.is_empty());

        let mut err_writer = FlakyFlush {
            written: Vec::new(),
            failures: std::collections::VecDeque::from([std::io::ErrorKind::BrokenPipe]),
        };
        assert_eq!(write_frame(&mut err_writer, b"bad"), Err(FileError::Io));
    }
}
