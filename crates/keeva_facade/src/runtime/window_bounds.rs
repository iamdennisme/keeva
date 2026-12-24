//! Desktop main-window bounds persistence backed by [`keeva_platform::AppStorage`].

use keeva_platform::AppStorage;
use serde::{Deserialize, Serialize};

pub(crate) const WINDOW_BOUNDS_KEY: &str = "window-bounds.json";
const MIN_WIDTH: i32 = 320;
const MIN_HEIGHT: i32 = 240;
const MAX_DIMENSION: i32 = 16_384;
const MAX_COORD: i32 = 65_536;
const MAX_JSON_BYTES: usize = 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct WindowBounds {
    pub(crate) x: i32,
    pub(crate) y: i32,
    pub(crate) width: i32,
    pub(crate) height: i32,
    #[serde(default)]
    pub(crate) maximized: bool,
}

impl WindowBounds {
    pub(crate) fn is_valid(self) -> bool {
        (MIN_WIDTH..=MAX_DIMENSION).contains(&self.width)
            && (MIN_HEIGHT..=MAX_DIMENSION).contains(&self.height)
            && (-MAX_COORD..=MAX_COORD).contains(&self.x)
            && (-MAX_COORD..=MAX_COORD).contains(&self.y)
    }
}

pub(crate) fn load_window_bounds(storage: &dyn AppStorage) -> Option<WindowBounds> {
    let bytes = storage
        .read_bounded(WINDOW_BOUNDS_KEY, MAX_JSON_BYTES)
        .ok()??;
    let bounds: WindowBounds = serde_json::from_slice(&bytes).ok()?;
    bounds.is_valid().then_some(bounds)
}

pub(crate) fn save_window_bounds(storage: &dyn AppStorage, bounds: WindowBounds) -> bool {
    if !bounds.is_valid() {
        return false;
    }
    let Ok(json) = serde_json::to_vec(&bounds) else {
        return false;
    };
    storage.write_atomic(WINDOW_BOUNDS_KEY, &json).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use keeva_platform::MemoryAppStorage;

    #[test]
    fn round_trips_valid_bounds_and_rejects_corrupt_or_out_of_range_values() {
        let storage = MemoryAppStorage::new();
        assert_eq!(load_window_bounds(&storage), None);

        let sample = WindowBounds {
            x: 120,
            y: 80,
            width: 1280,
            height: 820,
            maximized: true,
        };
        assert!(save_window_bounds(&storage, sample));
        assert_eq!(load_window_bounds(&storage), Some(sample));

        assert!(!save_window_bounds(
            &storage,
            WindowBounds {
                width: 100,
                ..sample
            }
        ));
        assert!(!save_window_bounds(
            &storage,
            WindowBounds {
                height: 100,
                ..sample
            }
        ));
        assert!(!save_window_bounds(
            &storage,
            WindowBounds {
                x: 100_000,
                ..sample
            }
        ));
        assert_eq!(load_window_bounds(&storage), Some(sample));

        storage
            .write_atomic(WINDOW_BOUNDS_KEY, b"{not valid json")
            .unwrap();
        assert_eq!(load_window_bounds(&storage), None);

        storage
            .write_atomic(
                WINDOW_BOUNDS_KEY,
                br#"{"x":0,"y":0,"width":20000,"height":800,"maximized":false}"#,
            )
            .unwrap();
        assert_eq!(load_window_bounds(&storage), None);
    }
}
