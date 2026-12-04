//! Explicit administrator scheduled-task operations. Never run tasks as live test fixtures.
use crate::{json, policy, State, Value};
use ring::digest::{digest, SHA256};
use std::{collections::HashSet, io::Read, time::Duration};
const SECOND: i64 = 10_000_000;
const DAY: i64 = 86400 * SECOND;
const YEAR: i64 = 365 * DAY;
const DAYS: [&str; 7] = [
    "Sunday",
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
];

fn request(state: &State, method: &str, path: &str, body: Option<Value>) -> Result<Value, String> {
    let req = ureq::AgentBuilder::new()
        .redirects(0)
        .timeout(Duration::from_secs(20))
        .build()
        .request(method, &format!("{}{path}", state.config.server))
        .set(
            "Authorization",
            &format!(
                "MediaBrowser Token=\"{}\"",
                state.token.as_deref().unwrap_or_default()
            ),
        )
        .set("Accept", "application/json");
    let response = match body { Some(value) => req.send_json(value), None => req.call() }
        .map_err(|_| "Jellyfin could not complete the scheduled-task request. Check permissions and connection. Refresh before retrying a submitted change; it may already have applied.".to_string())?;
    if ![200, 201, 202, 204].contains(&response.status()) {
        return Err("Jellyfin redirected or rejected the scheduled-task request. Refresh before retrying a change.".into());
    }
    let mut bytes = Vec::new();
    response
        .into_reader()
        .take(2 * 1024 * 1024 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| {
            "Could not read scheduled-task data. Refresh before retrying a change.".to_string()
        })?;
    if bytes.len() > 2 * 1024 * 1024 {
        return Err(
            "Scheduled-task response is too large. Refresh before retrying a change.".into(),
        );
    }
    if bytes.is_empty() {
        return Ok(Value::Null);
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| "Invalid scheduled-task response. Refresh before retrying a change.".into())
}
fn administrator(state: &State) -> Result<(), String> {
    if !state.configured() {
        return Err("Not signed in.".into());
    }
    let user = request(state, "GET", "/Users/Me", None)?;
    if user["Policy"]["IsAdministrator"] != true || user["Policy"]["IsDisabled"] == true {
        return Err("Scheduled tasks require an active administrator.".into());
    }
    Ok(())
}
fn text(v: &Value, key: &str, limit: usize) -> String {
    v[key]
        .as_str()
        .unwrap_or_default()
        .chars()
        .take(limit)
        .collect()
}
fn same_id(a: &str, b: &str) -> bool {
    a.replace('-', "").eq_ignore_ascii_case(&b.replace('-', ""))
}
fn validate_task(task: &Value) -> Result<(), String> {
    if !task["Id"].as_str().is_some_and(policy::guid)
        || !task["Name"].as_str().is_some_and(|n| {
            !n.trim().is_empty() && n.len() <= 512 && !n.chars().any(char::is_control)
        })
    {
        return Err("Jellyfin returned an invalid scheduled-task identity.".into());
    }
    Ok(())
}
fn tasks(state: &State) -> Result<Vec<Value>, String> {
    // TaskInfo has no enabled flag: use Jellyfin's own configurable-task filter.
    let data = request(
        state,
        "GET",
        "/ScheduledTasks?isHidden=false&isEnabled=true",
        None,
    )?;
    let rows = data
        .as_array()
        .ok_or("Jellyfin returned an invalid scheduled-task list.")?;
    if rows.len() > 500 {
        return Err("More than 500 scheduled tasks returned; pagination is not supported.".into());
    }
    let mut ids = HashSet::new();
    for task in rows {
        validate_task(task)?;
        if !ids.insert(
            task["Id"]
                .as_str()
                .unwrap()
                .replace('-', "")
                .to_ascii_lowercase(),
        ) {
            return Err("Jellyfin returned duplicate scheduled-task identities.".into());
        }
    }
    Ok(rows
        .iter()
        .filter(|t| t["IsHidden"] != true)
        .cloned()
        .collect())
}
fn identity(t: &Value) -> Value {
    json!({"id":t["Id"],"name":t["Name"],"key":t["Key"],"category":t["Category"],"description":t["Description"],"hidden":t["IsHidden"]})
}
fn revision(value: &Value) -> String {
    digest(&SHA256, &serde_json::to_vec(value).unwrap_or_default())
        .as_ref()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
fn execution_revision(t: &Value) -> String {
    let last = &t["LastExecutionResult"];
    revision(
        &json!({"identity":identity(t),"state":t["State"],"last":{"start":last["StartTimeUtc"],"end":last["EndTimeUtc"],"status":last["Status"],"id":last["Id"],"key":last["Key"]}}),
    )
}
fn schedule_revision(t: &Value) -> String {
    revision(&json!({"identity":identity(t),"triggers":t["Triggers"]}))
}
fn trigger(t: &Value) -> Result<Value, String> {
    let object = t.as_object().ok_or("A trigger must be an object.")?;
    if object.keys().any(|k| {
        ![
            "Type",
            "TimeOfDayTicks",
            "IntervalTicks",
            "DayOfWeek",
            "MaxRuntimeTicks",
        ]
        .contains(&k.as_str())
    }) {
        return Err("Unknown trigger fields cannot be edited safely here.".into());
    }
    let kind = t["Type"].as_str().ok_or("Choose a trigger type.")?;
    if ![
        "DailyTrigger",
        "WeeklyTrigger",
        "IntervalTrigger",
        "StartupTrigger",
    ]
    .contains(&kind)
    {
        return Err("Unknown trigger types are read-only here.".into());
    }
    let mut result = json!({"Type":kind,"TimeOfDayTicks":null,"IntervalTicks":null,"DayOfWeek":null,"MaxRuntimeTicks":null});
    if ["DailyTrigger", "WeeklyTrigger"].contains(&kind) {
        let n = t["TimeOfDayTicks"]
            .as_i64()
            .filter(|n| *n >= 0 && *n < DAY && n % SECOND == 0)
            .ok_or("Clock time must be a whole second within one day.")?;
        result["TimeOfDayTicks"] = json!(n);
    } else if !t["TimeOfDayTicks"].is_null() {
        return Err("This trigger type does not accept a clock time.".into());
    }
    if kind == "WeeklyTrigger" {
        let day = t["DayOfWeek"]
            .as_str()
            .filter(|d| DAYS.contains(d))
            .ok_or("Choose a valid weekday.")?;
        result["DayOfWeek"] = json!(day);
    } else if !t["DayOfWeek"].is_null() {
        return Err("Only weekly triggers accept a weekday.".into());
    }
    if kind == "IntervalTrigger" {
        let n = t["IntervalTicks"]
            .as_i64()
            .filter(|n| *n >= 60 * SECOND && *n <= YEAR && n % SECOND == 0)
            .ok_or("Interval must be whole seconds between 60 seconds and 365 days.")?;
        result["IntervalTicks"] = json!(n);
    } else if !t["IntervalTicks"].is_null() {
        return Err("Only interval triggers accept an interval.".into());
    }
    if !t["MaxRuntimeTicks"].is_null() {
        let n=t["MaxRuntimeTicks"].as_i64().filter(|n|*n>=SECOND&&*n<=YEAR&&n%SECOND==0).ok_or("Maximum runtime must be whole seconds between 1 second and 365 days, or null for no limit.")?;
        result["MaxRuntimeTicks"] = json!(n);
    }
    Ok(result)
}
fn triggers(raw: &Value) -> Result<Vec<Value>, String> {
    if raw.is_null() {
        return Ok(Vec::new());
    }
    let rows = raw
        .as_array()
        .filter(|r| r.len() <= 64)
        .ok_or("A schedule must contain at most 64 triggers.")?;
    rows.iter().map(trigger).collect()
}
fn summary(t: &Value) -> Value {
    let last = &t["LastExecutionResult"];
    let progress = t["CurrentProgressPercentage"]
        .as_f64()
        .filter(|p| p.is_finite() && *p >= 0.0 && *p <= 100.0);
    json!({"id":text(t,"Id",64),"name":text(t,"Name",512),"key":text(t,"Key",512),"description":text(t,"Description",8192),"category":text(t,"Category",512),"state":text(t,"State",128),"progress":progress,
        "lastResult":if last.is_object(){json!({"status":text(last,"Status",128),"startUtc":text(last,"StartTimeUtc",128),"endUtc":text(last,"EndTimeUtc",128),"hasError":last["ErrorMessage"].as_str().is_some_and(|s|!s.is_empty())||last["LongErrorMessage"].as_str().is_some_and(|s|!s.is_empty())})}else{Value::Null},
        "triggerCount":t["Triggers"].as_array().map_or(0,Vec::len),"canRun":t["State"]=="Idle","canCancel":t["State"]=="Running"})
}

/// Return only the task state needed to show Jellyfin's library scan progress.
/// The Key is stable across languages; localized display names are not used.
pub fn library_scan_status(state: &State) -> Result<Value, String> {
    administrator(state)?;
    // Use the same bounded, redirect-disabled endpoint read as task listing,
    // but malformed/ambiguous identities make progress unavailable rather than
    // turning a read-only Dashboard status check into a task-list failure.
    let data = request(
        state,
        "GET",
        "/ScheduledTasks?isHidden=false&isEnabled=true",
        None,
    )?;
    let Some(rows) = data.as_array().filter(|rows| rows.len() <= 500) else {
        return Err("Jellyfin returned an invalid scheduled-task list.".into());
    };
    let matches: Vec<&Value> = rows
        .iter()
        .filter(|task| task["Key"] == "RefreshLibrary")
        .collect();
    administrator(state)?;
    if matches.len() != 1 {
        return Ok(
            json!({"available":false,"state":"Unavailable","progress":null,"lastResult":null}),
        );
    }
    let task = matches[0];
    let Some(id) = task["Id"].as_str().filter(|id| policy::guid(id)) else {
        return Ok(
            json!({"available":false,"state":"Unavailable","progress":null,"lastResult":null}),
        );
    };
    if rows
        .iter()
        .filter(|row| row["Id"].as_str() == Some(id))
        .count()
        != 1
    {
        return Ok(
            json!({"available":false,"state":"Unavailable","progress":null,"lastResult":null}),
        );
    }
    let state_name = match task["State"].as_str() {
        Some("Idle") => "Idle",
        Some("Running") => "Running",
        Some("Cancelling") => "Cancelling",
        _ => "Unknown",
    };
    let progress = task["CurrentProgressPercentage"]
        .as_f64()
        .filter(|p| p.is_finite() && (0.0..=100.0).contains(p));
    let last = &task["LastExecutionResult"];
    let last_result = if last.is_object() {
        let status = match last["Status"].as_str() {
            Some("Completed") => "Completed",
            Some("Failed") => "Failed",
            Some("Cancelled") => "Cancelled",
            _ => "Unknown",
        };
        json!({"status":status,"startUtc":text(last,"StartTimeUtc",128),
            "endUtc":text(last,"EndTimeUtc",128),
            "hasError":last["ErrorMessage"].as_str().is_some_and(|s|!s.is_empty())
                || last["LongErrorMessage"].as_str().is_some_and(|s|!s.is_empty())})
    } else {
        Value::Null
    };
    Ok(json!({"available":true,"state":state_name,"progress":progress,"lastResult":last_result}))
}

pub fn handle(state: &State, params: &Value) -> Result<Value, String> {
    let action = params["action"].as_str().unwrap_or("list");
    if !["list", "get", "run", "cancel", "schedule.save"].contains(&action) {
        return Err("Unknown scheduled-tasks action.".into());
    }
    administrator(state)?;
    if !["list", "get"].contains(&action) && params["confirmed"] != true {
        return Err("Confirm this scheduled-task action first; tasks can modify server data or cause significant load.".into());
    }
    let rows = tasks(state)?;
    if action == "list" {
        let items: Vec<Value> = rows.iter().map(summary).collect();
        administrator(state)?;
        return Ok(json!({"tasks":items}));
    }
    let id = params["taskId"]
        .as_str()
        .filter(|s| policy::guid(s))
        .ok_or("Choose a valid task ID.")?;
    let matches: Vec<&Value> = rows
        .iter()
        .filter(|t| t["Id"].as_str().is_some_and(|s| same_id(s, id)))
        .collect();
    if matches.len() != 1 {
        return Err("Task is unavailable, disabled or hidden. Refresh the task list.".into());
    }
    let listed = matches[0];
    let id = listed["Id"].as_str().unwrap();
    let task = request(state, "GET", &format!("/ScheduledTasks/{id}"), None)?;
    validate_task(&task)?;
    if identity(&task) != identity(listed) || task["IsHidden"] == true {
        return Err("Scheduled-task identity changed. Refresh before continuing.".into());
    }
    if action == "get" {
        let parsed = triggers(&task["Triggers"]);
        let editable = parsed.is_ok() && task["State"] == "Idle";
        let read_only_reason = parsed.as_ref().err().cloned().unwrap_or_else(|| {
            if task["State"] != "Idle" {
                "Schedule editing is available only while the task is idle.".into()
            } else {
                String::new()
            }
        });
        let result = json!({"task":summary(&task),"triggers":parsed.unwrap_or_default(),"canEditTriggers":editable,"scheduleReadOnlyReason":read_only_reason,"scheduleRevision":schedule_revision(&task),"executionRevision":execution_revision(&task)});
        administrator(state)?;
        return Ok(result);
    }
    if action == "schedule.save" {
        if task["State"] != "Idle" {
            return Err("Wait until this task is idle before editing its schedule.".into());
        }
        if params["scheduleRevision"].as_str() != Some(&schedule_revision(&task)) {
            return Err(
                "Task identity or schedule changed on Jellyfin. Refresh before saving.".into(),
            );
        }
        let existing = triggers(&task["Triggers"])?;
        let proposed = params
            .get("triggers")
            .and_then(Value::as_array)
            .ok_or("Supply an explicit trigger array.")?;
        let proposed = triggers(&json!(proposed))?;
        if proposed == existing {
            return Err("No schedule changes to save.".into());
        }
        if proposed.is_empty()
            && !existing.is_empty()
            && (params["clearSchedules"] != true
                || params["confirmName"].as_str() != task["Name"].as_str())
        {
            return Err(
                "Type the exact task name and confirm removing all automatic triggers.".into(),
            );
        }
        administrator(state)?;
        request(
            state,
            "POST",
            &format!("/ScheduledTasks/{id}/Triggers"),
            Some(json!(proposed)),
        )?;
        return Ok(
            json!({"ok":true,"message":"Schedule update accepted. Refresh to verify. The server may make the task eligible immediately; no separate run request was sent."}),
        );
    }
    if params["executionRevision"].as_str() != Some(&execution_revision(&task)) {
        return Err(
            "Task identity, state or last execution changed. Refresh before running/canceling."
                .into(),
        );
    }
    if (action == "run" && task["State"] != "Idle")
        || (action == "cancel" && task["State"] != "Running")
    {
        return Err("Task is not in an eligible state for this action. Refresh its status.".into());
    }
    administrator(state)?;
    request(
        state,
        if action == "run" { "POST" } else { "DELETE" },
        &format!("/ScheduledTasks/Running/{id}"),
        None,
    )?;
    Ok(
        json!({"ok":true,"message":if action=="run"{"Run request accepted. Refresh to check progress/result; completion is not confirmed."}else{"Cancellation requested. Jellyfin may take time to stop; changes already made are not undone. Refresh to verify."}}),
    )
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn trigger_types_bounds_and_precision_are_strict() {
        for value in [
            json!({"Type":"DailyTrigger","TimeOfDayTicks":0}),
            json!({"Type":"WeeklyTrigger","TimeOfDayTicks":DAY-SECOND,"DayOfWeek":"Friday"}),
            json!({"Type":"IntervalTrigger","IntervalTicks":60*SECOND}),
            json!({"Type":"StartupTrigger","MaxRuntimeTicks":YEAR}),
        ] {
            assert!(trigger(&value).is_ok());
        }
        for value in [
            json!({"Type":"DailyTrigger","TimeOfDayTicks":DAY}),
            json!({"Type":"DailyTrigger","TimeOfDayTicks":1}),
            json!({"Type":"WeeklyTrigger","TimeOfDayTicks":0,"DayOfWeek":"Bad"}),
            json!({"Type":"IntervalTrigger","IntervalTicks":59*SECOND}),
            json!({"Type":"StartupTrigger","Extra":"do not lose this"}),
            json!({"Type":"FutureTrigger"}),
            json!({"Type":"StartupTrigger","MaxRuntimeTicks":0}),
            json!({"Type":"StartupTrigger","IntervalTicks":SECOND}),
        ] {
            assert!(trigger(&value).is_err(), "{value}");
        }
        assert!(triggers(&json!(vec![json!({"Type":"StartupTrigger"}); 65])).is_err());
    }
    #[test]
    fn progress_does_not_invalidate_cancel_but_an_execution_or_schedule_change_does() {
        let mut t = json!({"Id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","Name":"Synthetic task","State":"Running","CurrentProgressPercentage":1,"LastExecutionResult":{"StartTimeUtc":"old"},"Triggers":[]});
        let execution = execution_revision(&t);
        let schedule = schedule_revision(&t);
        t["CurrentProgressPercentage"] = json!(20);
        assert_eq!(execution, execution_revision(&t));
        t["LastExecutionResult"]["StartTimeUtc"] = json!("new");
        assert_ne!(execution, execution_revision(&t));
        assert_eq!(schedule, schedule_revision(&t));
        t["Triggers"] = json!([{"Type":"StartupTrigger"}]);
        assert_ne!(schedule, schedule_revision(&t));
    }
}
