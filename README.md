<p align="center">
  <img src="Resources/AppIcon.svg" width="112" height="112" alt="Pi Menu Monitor icon, a mint chip with a white π">
</p>

<h1 align="center">Pi Menu Monitor</h1>

<p align="center">
  <a href="https://github.com/givtaj/pi-menu-monitor/releases/download/v0.1.3/Pi-Menu-Monitor-0.1.3-macOS-arm64.zip"><img src="docs/download-macos.svg" width="246" alt="Download Pi Menu Monitor v0.1.3 for macOS (Apple Silicon, ZIP)"></a>
  <br>
  Apple Silicon · v0.1.3 · 1.30 MB ZIP · <a href="https://github.com/givtaj/pi-menu-monitor/releases/tag/v0.1.3">Installation guide</a>
</p>

See CPU, GPU, memory, storage and temperature in the macOS menu bar. Click the
readings to check the fan, uptime, throttling, CI and top processes. The panel
opens below the menu bar and grows downward as you expand a section.

<p align="center">
  <img src="docs/menu-bar.png" width="380" alt="Menu bar in demo mode with CPU, GPU, RAM, SD and temperature readings">
</p>
<p align="center">
  <img src="docs/overview.png" width="330" align="top" alt="Light mode with live metrics, a CI warning and dashboard controls">
  &nbsp;
  <img src="docs/details.png" width="330" align="top" alt="Dark mode with the CI runner and top process expanded">
</p>

*All three screenshots use [synthetic data](Tests/Fixtures/pi-stats.v1.json).*

Monitoring is read-only by default. The offline demo works without a Raspberry Pi.
For live readings, bring a service that implements [`pi-stats.v1`](docs/pi-stats.v1.md).
This project does not install a server on the Pi.

## Try the demo

If you installed the app in Applications, quit it and run this in Terminal.

```sh
open -n "/Applications/Pi Menu Monitor.app" --args --demo
```

To build from source, use an Apple Silicon Mac with Apple's Command Line Tools
or Xcode and a recent Swift compiler with the macOS 15 SDK or newer.
The build checks for 6 GiB of
free space before compiling. It uses Apple frameworks and downloads no packages.
From the unpacked source folder, run these commands.

```sh
./build.sh "$PWD/build/local.noindex"
open -n "$PWD/build/local.noindex/Pi Menu Monitor.app" --args --demo
```

Look for **Demo** in the [menu bar](docs/demo.png). Expand **CI** and **Top processes**, then
press Escape to dismiss the panel. Click the readings to reopen it. The demo
reads a [bundled fixture](Tests/Fixtures/pi-stats.v1.json) and skips networking
and saved settings. Choose **Quit** before switching to live mode.

The build refuses to overwrite an existing folder. For subsequent builds, run
`./build.sh` without arguments and use the new app path it prints. The default
builds go under `build/Products.noindex` to keep test copies out of Spotlight.

## Connect a Pi

1. Confirm your service returns [compatible JSON](docs/pi-stats.v1.md) at
   `/stats.json`. A stock Raspberry Pi OS installation needs a separate service.
2. Quit the old version if it is running. Move **Pi Menu Monitor.app** into
   your Applications folder, replacing the previous copy. Open the mint chip
   with the white π. Look for **Pi setup** in the menu bar. The app has no Dock icon.
   Opening it again from Spotlight brings the existing panel back.
3. Enter the service's base address, for example `http://pi.local:8099`. Omit
   `/stats.json`, credentials, query and fragment. Choose **Apply address**.
   Allow local network access if macOS asks and you trust that network.
4. Look for **Live**. Use **Configure** to change the address, the circular
   arrow to refresh, or **Open dashboard** to open the base URL in your browser.

The app makes a read-only request every ten seconds and refreshes when opened.
A failed request hides the readings. If **Pi offline** persists, check the address,
the network and the [response format](docs/pi-stats.v1.md#check-a-sample-offline).
A dash means a reading is unavailable. **Pi!** indicates a warning in the panel.
CI status alone cannot tell you whether it is safe to turn off a machine.

## Optional SSH shutdown

In v0.1.3, **Shut down the Pi** appears below the dashboard button when a Pi
is configured. Shutdown is off by default and unavailable in the demo.
You can see CI idle time and expand runner details without enabling shutdown.

1. Connect the monitor to your Pi. Expand **Shut down the Pi**, enter a trusted
   SSH alias or `user@host` for **that same Pi**, then choose **Enable shutdown**.
   The app checks CI at the metrics address. It can't verify that your SSH
   destination points to the same machine.
2. Before shutting down, check for work outside CI. Choose **Shut down…**,
   verify the destination and choose **Shut down now**. To back out, choose
   **Cancel** or close the panel before the final check finishes.
3. The app waits just over two seconds to let short-lived samples expire, then
   requests CI status again. It requires live, idle CI with an affirmative
   `ok_to_power_off` flag, no conflicting runner and no guard hold. A job could
   still start after the check. You may need physical access to turn the Pi back on.

The Mac uses its existing SSH configuration, a previously verified host key
and noninteractive key authentication. Use an alias for custom ports or IPv6.
The only remote command is `sudo -n systemctl poweroff`. It requires permission
to run without a password. The app never asks for a password or changes SSH or
sudo settings. If SSH disconnects before confirming, check the Pi before retrying.
There is no automatic retry.

Choose **Disable** to forget the SSH destination. Applying a different metrics
address also clears it.

## Privacy and security

- Use a trusted service. Prefer HTTPS or a trusted tunnel. Local HTTP is plaintext.
  Keep unauthenticated metrics off the public Internet. The app uses Apple's
  [local networking exception](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking).
- The metrics address and optional SSH destination are saved in local app
  preferences. The app starts with no preset server. It declines HTTP redirects for metrics, uses an
  ephemeral session and accepts response bodies up to 256 KiB after download.
  The dashboard opens separately in your browser only when you choose it.
- No incoming listener, telemetry or automatic login item. The metrics service
  cannot supply an SSH destination or command.
  The app can show process names and job labels. Use demo mode for screenshots
  and synthetic examples for bug reports.
- To remove the app, disable shutdown if enabled, quit and move its bundle to
  Trash. To forget a saved address, quit first, then run
  `defaults delete com.givtaj.PiMenuMonitor endpoint`.

## Develop and test

Run `./test.sh` to build a temporary app, verify its ad hoc signature and exercise
the CLI, decoder, offline state, shutdown checks and multi-display layout
calculations. Shutdown tests use simulated readings and a fake sender. They
inspect the SSH arguments without starting SSH. The same
command runs in the [Apple Silicon CI workflow](.github/workflows/ci.yml).
Tests use synthetic data. For a visual check, try the demo above.

The build targets arm64 and declares macOS 13 as its minimum deployment target.
The local build and UI were tested on Apple Silicon with macOS 27.2.1 and Swift
6.4.2. Earlier macOS releases and Intel Macs have not been tested. Source builds
are ad hoc signed locally and have no Developer ID signature or notarization.

[Learn Swift with this project](docs/LEARN-SWIFT.md) · [Response contract](docs/pi-stats.v1.md) · [MIT license](LICENSE)
