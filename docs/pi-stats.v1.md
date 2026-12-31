# `pi-stats.v1` response contract

Pi Menu Monitor reads one JSON object per request. A compatible service can start
with just these four fields.

```json
{
  "schema": "pi-stats.v1",
  "cpu": { "percent": 32 },
  "memory": { "percent": 19, "used_bytes": 19, "total_bytes": 100 },
  "disk": { "percent": 31, "used_bytes": 31, "total_bytes": 100 }
}
```

## Check a sample offline

After [building the app](../README.md), run this from the project root to feed the
[synthetic fixture](../Tests/Fixtures/pi-stats.v1.json) to its decoder.

```sh
"build/local.noindex/Pi Menu Monitor.app/Contents/MacOS/PiMenuMonitor" --check-json \
  < Tests/Fixtures/pi-stats.v1.json
```

The last line should match this output.

```text
CPU 32% · GPU 0% · RAM 19% · SD 31% · TEMP 59°
```

The command reads standard input without opening the menu or contacting a server.
An invalid sample returns a nonzero exit code. This check covers decoding and
display values only. Test HTTP behavior separately.

## HTTP and privacy

- The app sends `GET /stats.json` with `Accept: application/json` every ten seconds.
  Opening the panel or clicking Refresh can trigger an extra request.
- Return a successful 2xx response with a JSON body up to 256 KiB. The client
  declines redirects. A failed request or invalid body hides live metrics.
- Keep the service on a trusted network or use a secure tunnel. Omit optional
  details that could reveal private activity. Use short display labels for
  processes and jobs. Keep command lines, secrets and personal data out of responses.

## Required fields

| Field | JSON value |
| --- | --- |
| `schema` | Exact string `"pi-stats.v1"`. The client rejects other versions. |
| `cpu.percent` | Number from 0 through 100. |
| `memory`, `disk` | Each object includes `percent` from 0 through 100 and two integer byte counts. `total_bytes` must be positive. `used_bytes` ranges from zero through `total_bytes`. Both counts must fit a signed 64-bit integer. |

The client displays the reported percentages directly and rounds menu values to
whole units. Send numbers as JSON numbers. Strings such as `"32%"` fail decoding.

## Optional fields

Optional fields may be absent or `null`. If supplied, each value must have its
declared type. Unknown fields are ignored. Missing GPU and temperature readings
appear as `—`. A reported GPU value of zero appears as `0%`.

| Field | JSON value |
| --- | --- |
| `cpu.cores`, `cpu.mhz` | Integers for core count and clock speed in MHz. |
| `cpu.load` | Array of numbers for load averages. |
| `gpu` | Object with optional `percent`, a number from 0 through 100. |
| `temperature_c` | Number from −40 through 150 in degrees Celsius. |
| `fan_detected`, `fan_rpm` | Boolean for sensor detection and integer for revolutions per minute. A detected fan can report zero RPM. |
| `throttle` | Object with optional arrays of strings `now` and `since_boot`. |
| `guard` | Status string. The client warns on `"hold"` and `"off"`. |
| `uptime_s` | Integer count of seconds since boot. |
| `canvas`, `claude_sessions` | Optional integration status string and integer session count, respectively. |
| `ci` | Object requiring a `state` string. Optional fields are `idle_s` (whole seconds idle), `ok_to_power_off` (boolean), `summary` (string) and `runners` (array of runner objects). |
| `ci.runners[]` | Each runner requires `name` and `state` strings. `for_s` is the optional time in this state in whole seconds. `job`, `last_job` and `last_result` are optional strings. |
| `top` | Array of process objects. Each requires `name` (string), `cpu_percent` (number) and `rss_mb` (number, resident memory in MB). Both numbers must be nonnegative and below 2⁶³. A process using several cores can exceed 100% CPU. |

The client warns about CI activity when `ci.state` is `"running"` or
`ci.ok_to_power_off` is `false`. This flag covers CI alone.

For example, the following optional `ci` object shows 3 h 49 min of idle time.

```json
{
  "state": "idle",
  "idle_s": 13740,
  "ok_to_power_off": true,
  "runners": [
    { "name": "demo-runner", "state": "idle", "for_s": 13740, "last_job": "build", "last_result": "success" }
  ]
}
```

In v0.1.3 the [optional shutdown control](../README.md#optional-ssh-shutdown)
requires `state` to equal `"idle"` and `ok_to_power_off` to be explicitly true.
Any supplied runner must be idle and have no active job. Negative durations,
a guard hold or missing CI block the action. The service remains read-only.
There is no HTTP shutdown route or command field.

See [PiStats.swift](../Sources/PiStats.swift) for the decoder and
[PiStatsTests.swift](../Tests/PiStatsTests.swift) for boundary cases.
