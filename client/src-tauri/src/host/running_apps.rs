use std::ffi::{CStr, c_char, c_void};
use std::ptr::NonNull;

use airhand_proto::session::{AppWindow, ApplicationState, HostMsg, RunningApp};

unsafe extern "C" {
    fn ah_apps_snapshot(json: *mut *mut c_char) -> *mut c_void;
    fn ah_apps_release(snapshot: *mut c_void);
    fn ah_apps_activate(snapshot: *mut c_void, index: u32) -> i32;
}

// Immutable NSArray of NSRunningApplication instances. No process identifiers on the wire.
struct Snapshot(NonNull<c_void>);
// Only accessed by one worker at a time. ARC can release the array on any thread.
unsafe impl Send for Snapshot {}
impl Drop for Snapshot {
    fn drop(&mut self) {
        unsafe { ah_apps_release(self.0.as_ptr()) };
    }
}

#[derive(serde::Deserialize)]
struct Row {
    title: String,
    bundle: String,
    active: bool,
    icon: Option<String>,
}

fn snapshot(base: u32) -> Option<(Snapshot, Vec<AppWindow>)> {
    let mut json = std::ptr::null_mut();
    let apps = Snapshot(NonNull::new(unsafe { ah_apps_snapshot(&mut json) })?);
    let rows = unsafe { serde_json::from_slice::<Vec<Row>>(CStr::from_ptr(json).to_bytes()) };
    unsafe { libc::free(json.cast()) };
    let windows = rows
        .ok()?
        .into_iter()
        .enumerate()
        .map(|(index, row)| AppWindow {
            id: base + index as u32,
            title: row.title,
            width: 0,
            height: 0,
            app: Some(RunningApp {
                bundle: row.bundle,
                active: row.active,
                icon: row.icon,
            }),
        })
        .collect();
    Some((apps, windows))
}

#[derive(Default)]
pub(super) struct Library {
    base: u32,
    snapshot: Option<Snapshot>,
}

impl Library {
    pub async fn handle(&mut self, selection: Option<u32>) -> HostMsg {
        let mut state = ApplicationState::Failed;
        let mut windows = Vec::new();
        if let Some(id) = selection {
            if let Some(apps) = self.snapshot.take()
                && let Some(index) = id.checked_sub(self.base)
                && tokio::task::spawn_blocking(move || {
                    let apps = apps;
                    unsafe { ah_apps_activate(apps.0.as_ptr(), index) != 0 }
                })
                .await
                .unwrap_or(false)
            {
                state = ApplicationState::Active;
            }
        } else {
            self.snapshot = None;
            // Never reuse a stale selection on a refreshed list (up to 128 entries).
            self.base = self.base.wrapping_add(128);
            let base = self.base;
            if let Ok(Some((apps, rows))) =
                tokio::task::spawn_blocking(move || snapshot(base)).await
            {
                state = ApplicationState::Choose;
                self.snapshot = Some(apps);
                windows = rows;
            }
        }
        HostMsg::Applications {
            state,
            windows,
            first_seq: 0,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn mac_app_list_fits_the_control_lane_and_rejects_stale_selections() {
        let mut library = Library::default();
        let msg = library.handle(None).await;
        assert!(matches!(
            msg,
            HostMsg::Applications {
                state: ApplicationState::Choose,
                ..
            }
        ));
        assert!(airhand_proto::framing::encode(&msg).len() + 64 < airhand_proto::MAX_CONTROL_MSG);
        let stale = library.base;
        library.handle(None).await;
        assert!(matches!(
            library.handle(Some(stale)).await,
            HostMsg::Applications {
                state: ApplicationState::Failed,
                ..
            }
        ));
    }
}
