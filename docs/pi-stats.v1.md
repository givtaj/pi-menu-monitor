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
| `ci` | Object requiring a `state` string. Optional fields are `ok_to_power_off` (boolean), `summary` (string) and `runners` (array of runner objects). |
| `ci.runners[]` | Each runner requires `name` and `state` strings. `job` and `last_result` are optional strings. |
| `top` | Array of process objects. Each requires `name` (string), `cpu_percent` (number) and `rss_mb` (number, resident memory in MB). Both numbers must be nonnegative and below 2⁶³. A process using several cores can exceed 100% CPU. |

The client warns about CI activity when `ci.state` is `"running"` or
`ci.ok_to_power_off` is `false`. This flag covers CI alone. The client has no
power controls.

See [PiStats.swift](../Sources/PiStats.swift) for the decoder and
[PiStatsTests.swift](../Tests/PiStatsTests.swift) for boundary cases.
