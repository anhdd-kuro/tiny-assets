//! Stateless queue transitions. The AppKit host owns I/O and the serialized snapshot.
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Output {
    source: String,
    output_path: String,
    original_bytes: u64,
    output_bytes: u64,
    saved_bytes: i64,
    width: u64,
    height: u64,
    skipped: bool,
    #[serde(default)]
    output_fingerprint: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    remote_location: Option<String>,
}

#[derive(Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
enum Status {
    #[default]
    Queued,
    Processing,
    Completed,
    Failed,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Job {
    id: String,
    source: String,
    name: String,
    original_bytes: u64,
    #[serde(default)]
    reserved_bytes: u64,
    #[serde(default)]
    state: Status,
    result: Option<Output>,
    error: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    phase: Option<String>,
}

impl Job {
    fn busy(&self) -> bool {
        matches!(self.state, Status::Queued | Status::Processing)
    }
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Activity {
    id: String,
    timestamp: String,
    action: String,
    file: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    output_path: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    original_bytes: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    output_bytes: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Default, Deserialize, Serialize)]
#[serde(default)]
struct Queue {
    jobs: Vec<Job>,
    history: Vec<Activity>,
    paused: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Event {
    action: String,
    #[serde(default)]
    id: String,
    #[serde(default)]
    timestamp: String,
    #[serde(default)]
    source: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    original_bytes: u64,
    #[serde(default)]
    history_action: String,
    #[serde(default)]
    reserved_bytes: u64,
    #[serde(default)]
    budget: u64,
    result: Option<Output>,
    error: Option<String>,
}

impl Event {
    fn activity(&self, action: &str, path: &str) -> Activity {
        Activity {
            id: format!("{}-{action}-{}", self.id, self.timestamp),
            timestamp: self.timestamp.clone(),
            action: action.to_owned(),
            file: (!path.is_empty()).then(|| path.to_owned()),
            error: None,
            output_path: None,
            original_bytes: None,
            output_bytes: None,
        }
    }

    // Never persist unstructured errors from the native services.
    fn error_key(&self) -> String {
        self.error
            .as_deref()
            .filter(|key| {
                key.starts_with("error.")
                    && key.len() <= 80
                    && key.bytes().all(|c| c.is_ascii_alphabetic() || c == b'.')
            })
            .unwrap_or("error.operationFailed")
            .to_owned()
    }
}

fn record(history: &mut Vec<Activity>, entry: Activity) {
    let index = history.partition_point(|old| old.timestamp > entry.timestamp);
    history.insert(index, entry);
    history.truncate(500);
}

fn advance(job: &mut Job, history: &mut Vec<Activity>, mut event: Event) {
    if event.action == "retry" && job.state == Status::Failed {
        job.state = Status::Queued;
        job.error = None;
        return;
    }
    if job.state != Status::Processing {
        return;
    }
    match event.action.as_str() {
        "fail" => {
            let action = if job.result.is_some() {
                "uploadFailed"
            } else {
                "failed"
            };
            let mut entry = event.activity(action, &job.source);
            job.state = Status::Failed;
            job.error = Some(event.error_key());
            entry.error.clone_from(&job.error);
            record(history, entry);
        }
        "upload" | "complete" => {
            if let Some(output) = event.result.take() {
                if output.source != job.source {
                    return;
                }
                if job.result.is_none() {
                    let action = if output.skipped {
                        "skipped"
                    } else {
                        "compressed"
                    };
                    let mut entry = event.activity(action, &job.source);
                    entry.output_path = Some(output.output_path.clone());
                    entry.original_bytes = Some(output.original_bytes);
                    entry.output_bytes = Some(output.output_bytes);
                    record(history, entry);
                }
                job.result = Some(output);
            }
            let Some(output) = &job.result else { return };
            if event.action == "upload" {
                job.phase = Some("uploading".into());
                return;
            }
            if output.remote_location.is_some() {
                let mut entry = event.activity("uploaded", &job.source);
                entry.output_path = Some(output.output_path.clone());
                record(history, entry);
            }
            job.state = Status::Completed;
        }
        _ => {}
    }
}

// Zero reserves the queue exclusively. Check headroom without adding estimates.
#[unsafe(no_mangle)]
pub extern "C" fn ta_can_pair(first: u64, second: u64, budget: u64) -> bool {
    first > 0 && second > 0 && first < budget && second <= budget - first
}

impl Queue {
    fn apply(&mut self, event: Event) {
        match event.action.as_str() {
            "pause" => self.paused = true,
            "resume" => self.paused = false,
            "clearHistory" => self.history.clear(),
            "clear" => self.jobs.retain(Job::busy),
            "remove" => self
                .jobs
                .retain(|job| job.id != event.id || job.state == Status::Processing),
            "history" => {
                let mut entry = event.activity(&event.history_action, &event.source);
                entry.error = event.error.as_ref().map(|_| event.error_key());
                record(&mut self.history, entry);
            }
            "enqueue" => {
                if event.id.is_empty()
                    || event.source.is_empty()
                    || self
                        .jobs
                        .iter()
                        .any(|job| job.id == event.id || (job.source == event.source && job.busy()))
                {
                    return;
                }
                let action = if event.history_action == "watchDetected" {
                    "watchDetected"
                } else {
                    "detected"
                };
                record(&mut self.history, event.activity(action, &event.source));
                self.jobs.push(Job {
                    id: event.id,
                    source: event.source,
                    name: event.name,
                    original_bytes: event.original_bytes,
                    reserved_bytes: 0,
                    state: Status::Queued,
                    result: None,
                    error: None,
                    phase: None,
                });
            }
            "start" => {
                if self.paused {
                    return;
                }
                let mut active = self
                    .jobs
                    .iter()
                    .filter(|job| job.state == Status::Processing);
                if active.next().is_some_and(|first| {
                    !ta_can_pair(first.reserved_bytes, event.reserved_bytes, event.budget)
                }) || active.next().is_some()
                {
                    return;
                }
                let Some(job) = self.jobs.iter_mut().find(|job| job.state == Status::Queued) else {
                    return;
                };
                if !event.id.is_empty() && job.id != event.id {
                    return;
                }
                job.reserved_bytes = event.reserved_bytes;
                job.state = Status::Processing;
                job.phase = Some(
                    if job.result.is_some() {
                        "uploading"
                    } else {
                        "compressing"
                    }
                    .into(),
                );
            }
            _ => {
                if let Some(index) = self.jobs.iter().position(|job| job.id == event.id) {
                    if event.action == "retry"
                        && self
                            .jobs
                            .iter()
                            .any(|job| job.busy() && job.source == self.jobs[index].source)
                    {
                        return;
                    }
                    advance(&mut self.jobs[index], &mut self.history, event);
                }
            }
        }
    }
}

pub(crate) fn transition(state: &[u8], event: &[u8]) -> Option<Vec<u8>> {
    let mut queue: Queue = serde_json::from_slice(state).ok()?;
    queue.apply(serde_json::from_slice(event).ok()?);
    serde_json::to_vec(&queue).ok()
}

#[derive(Default, Serialize)]
struct Summary {
    pending: usize,
    failed: usize,
    completed: usize,
    saved: u64,
    original: u64,
    active: bool,
}

pub(crate) fn summary(state: &[u8]) -> Option<Vec<u8>> {
    let queue: Queue = serde_json::from_slice(state).ok()?;
    let mut stats = Summary::default();
    for job in queue.jobs {
        match job.state {
            Status::Queued => stats.pending += 1,
            Status::Processing => stats.active = true,
            Status::Failed => stats.failed += 1,
            Status::Completed => {
                stats.completed += 1;
                if let Some(result) = job.result {
                    stats.original = stats.original.checked_add(result.original_bytes)?;
                    stats.saved = stats.saved.checked_add(result.saved_bytes.max(0) as u64)?;
                }
            }
        }
    }
    serde_json::to_vec(&stats).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{Value, json};

    fn send(state: &mut Value, event: Value) {
        let data = transition(
            &state.to_string().into_bytes(),
            &event.to_string().into_bytes(),
        )
        .unwrap();
        *state = serde_json::from_slice(&data).unwrap();
    }

    #[test]
    fn retry_keeps_output_and_pause_blocks_only_new_jobs() {
        let mut s = json!({});
        for (id, source) in [("a", "/a"), ("b", "/a"), ("c", "/c")] {
            send(
                &mut s,
                json!({"action":"enqueue","id":id,"source":source,"historyAction":"watchDetected"}),
            );
        }
        assert_eq!(s["jobs"].as_array().unwrap().len(), 2);
        assert_eq!(s["jobs"][0].get("result"), Some(&Value::Null));
        send(&mut s, json!({"action":"start"}));
        send(&mut s, json!({"action":"start"}));
        assert_eq!(s["jobs"][1]["state"], "queued");
        send(&mut s, json!({"action":"pause"}));
        send(&mut s, json!({"action":"remove","id":"a"}));
        let mut output = json!({"source":"/a","outputPath":"/b","originalBytes":7,"outputBytes":10,"savedBytes":-3,"width":5,"height":5,"skipped":false});
        send(&mut s, json!({"action":"upload","id":"a","result":output}));
        send(
            &mut s,
            json!({"action":"fail","id":"a","error":"sensitive"}),
        );
        assert_eq!(s["history"][0]["action"], "uploadFailed");
        assert!(!s.to_string().contains("sensitive"));
        send(&mut s, json!({"action":"retry","id":"a"}));
        send(&mut s, json!({"action":"start"}));
        assert_eq!(s["jobs"][0]["state"], "queued");
        send(&mut s, json!({"action":"resume"}));
        send(&mut s, json!({"action":"start"}));
        assert_eq!(s["jobs"][0]["phase"], "uploading");
        output["remoteLocation"] = json!("s3://bucket/key");
        send(
            &mut s,
            json!({"action":"complete","id":"a","result":output}),
        );
        assert_eq!(s["history"][0]["action"], "uploaded");
        assert_eq!(s["history"][2]["action"], "compressed");
        let stats: Value =
            serde_json::from_slice(&summary(s.to_string().as_bytes()).unwrap()).unwrap();
        assert_eq!(
            stats,
            json!({"pending":1,"failed":0,"completed":1,"saved":0,"original":7,"active":false})
        );
        send(&mut s, json!({"action":"clear"}));
        assert_eq!(s["jobs"][0]["id"], "c");
    }

    #[test]
    fn auto_limits_concurrency_preserves_fifo_and_drains_on_pause() {
        let mut s = json!({});
        for id in ["a", "b", "c"] {
            send(&mut s, json!({"action":"enqueue","id":id,"source":id}));
        }
        let start = |id: &str, bytes: u64| json!({"action":"start","id":id,"reservedBytes":bytes,"budget":100});
        send(&mut s, start("a", 60));
        send(&mut s, start("c", 10));
        send(&mut s, start("b", 41));
        assert_eq!(s["jobs"][1]["state"], "queued");
        assert_eq!(s["jobs"][2]["state"], "queued");
        send(&mut s, start("b", 40));
        send(&mut s, start("c", 10));
        assert_eq!(s["jobs"][0]["state"], "processing");
        assert_eq!(s["jobs"][1]["state"], "processing");
        assert_eq!(s["jobs"][2]["state"], "queued");
        send(&mut s, json!({"action":"pause"}));
        send(&mut s, json!({"action":"fail","id":"b"}));
        send(&mut s, start("c", 10));
        assert_eq!(s["jobs"][2]["state"], "queued");
        send(&mut s, json!({"action":"resume"}));
        send(&mut s, start("c", 10));
        assert_eq!(s["jobs"][2]["state"], "processing");
        send(&mut s, json!({"action":"enqueue","id":"b2","source":"b"}));
        send(&mut s, json!({"action":"retry","id":"b"}));
        assert_eq!(s["jobs"][1]["state"], "failed");
    }

    #[test]
    fn exclusive_and_oversized_jobs_cannot_pair() {
        for (first, second) in [(0, 10), (10, 0), (u64::MAX, 10), (10, u64::MAX)] {
            assert!(!ta_can_pair(first, second, u64::MAX));
        }
    }

    #[test]
    fn history_is_bounded_and_newest_first() {
        let mut s = Queue::default();
        for i in (0..510).rev() {
            s.apply(serde_json::from_value(json!({"action":"history","historyAction":"watchStarted","timestamp":format!("{i:03}")})).unwrap());
        }
        assert_eq!(s.history.len(), 500);
        assert_eq!(s.history[0].timestamp, "509");
        assert_eq!(s.history[499].timestamp, "010");
        assert!(transition(b"{}", b"bad").is_none());
        assert!(transition(b"{}", b"{}").is_none());
    }
}
