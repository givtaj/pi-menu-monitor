# Learn Swift by building Pi Menu Monitor

## Keep the panel below the menu bar

Open [PanelLayout.swift](../Sources/PanelLayout.swift). In AppKit screen coordinates,
the origin of a rectangle sits at its lower left and **y increases upward**. To
keep a panel's top fixed while its content grows, subtract its height from the top.

```swift
let top = min(anchor.minY, visible.maxY) - gap
let height = min(ceil(contentHeight), top - visible.minY - gap)
```

The first line picks the lower of the button's bottom and the usable screen's
top, then leaves a four-point gap. The second keeps the bottom clear of the Dock.
The returned frame uses `y: top - height`. If the top is 1046 and the height
grows from 499 to 627, the bottom moves from 547 to 419. The top stays at 1046.

[MenuPanel.swift](../Sources/MenuPanel.swift) converts the button's local bounds
to window coordinates and then to screen coordinates. It uses that window's
screen, so a display to the left of the primary screen can have negative x
coordinates. SwiftUI reports content height changes with `onGeometryChange`.
The enclosing `ScrollView` handles content too tall to fit.

**Try it.** Predict which edges will move when you expand **Top processes** in
the [demo](../README.md#try-the-demo). Compare the result with
[PanelLayoutTests.swift](../Tests/PanelLayoutTests.swift). Add a case with a
display above the primary one and run `./test.sh`.

## Trace one reading

1. [PiStats.swift](../Sources/PiStats.swift) defines a `Decodable` structure for
   each JSON object. If you know Rust, `Double?` works like `Option<f64>`.
   A missing GPU value becomes a dash, while zero is a valid measurement.
2. [MonitorStore.swift](../Sources/MonitorStore.swift) owns the latest snapshot.
   A request captures the current generation. Changing the address increments
   that counter so an old response cannot overwrite a newer connection.
3. [MenuPopover.swift](../Sources/MenuPopover.swift) observes the store and draws
   the rows. [Main.swift](../Sources/Main.swift) updates the status item and
   toggles the panel. The demo feeds both views from the same synthetic snapshot.

## Why an optional Boolean matters

In [PiStats.swift](../Sources/PiStats.swift), `okToPowerOff` has type `Bool?`.
It can be `true`, `false` or `nil` when the service omits the field.

```swift
state == "idle" && okToPowerOff == true && (idleS ?? 0) >= 0 && runnersIdle
```

Only an explicit `true` passes the second check. Writing `okToPowerOff != false`
would also accept a missing answer. In [the flow tests](../Tests/ShutdownFlowTests.swift),
follow the case where CI starts running between confirmation and the final
request. The fake sender records no attempt.
