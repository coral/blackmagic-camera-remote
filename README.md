# BM Remote

Single-camera Blackmagic REST controller for macOS 14+. Requires Swift 6.2 or later and the macOS SDK.

```sh
swift run BMRemote
swift test
./install.sh --build-only
open ".build/BM Remote.app"
```

To install in `~/Applications` and launch, run `./install.sh --launch`. Quit the previous copy first. The app is locally signed. Launch at login is available in the app bundle.

Click the video icon in the menu bar. In Setup, select a Bonjour camera or enter its hostname or IP. The initial address is `10.0.1.153`. Allow Local Network access when prompted. The remote keeps its connection while the panel is hidden.

- Click a numbered scene key to recall that camera preset. Hover for its name. Store opens Setup.
- Click a digital readout to select a supported value or edit it. Return or clicking elsewhere applies an edit, Escape cancels it. Drag knobs vertically or scroll over them. Shift-drag for fine adjustment.
- Color changes apply live. The wheel edits RGB, the track edits luma. Use the reset arrow beside a wheel to restore its neutral values.
- Audio controls depend on the selected camera input. A fixed gain has no fader. The Pocket 4K REST API reports gain settings only.
- Right-click or Control-click the menu bar icon and choose Quit BM Remote, or quit from Setup. Closing the panel or quitting the app leaves camera recording unchanged.
- Under Shutter, Angle and Speed change the unit. Auto Exposure offers Off (manual), Once (one adjustment), and Auto (continuous).
- Click the format readout or Format tab. Each selection takes effect immediately while idle. Changing resolution keeps the current codec and frame rate where supported and selects compatible values otherwise.

## Development

- `CameraCore`: the connection to the camera and its state. `Camera` loads every property over REST, follows changes over the websocket, and polls what the camera sends no events for. `Endpoint` lists the paths. `ClipWatcher` runs Auto Transfer.
- `PanelKit`: controls that know nothing about cameras, such as knobs, keys, and readouts.
- `BMRemote`: the app, with one file per page. `Console` is the frame around them. A control is shown only if the camera reports its property.

To save an image of every page, use a debug build. This only reads from the camera:

```sh
swift run BMRemote --inspect /tmp -cameraAddress 10.0.1.153
```

The camera serves its own API reference at `/control/documentation.html`.

## Auto Transfer

In Setup, choose a folder, enable Auto Transfer while idle, then wait for WATCHING above the camera name. The first scan of each mounted card skips its existing files. Leave BM Remote running. The panel can stay closed.

The watcher checks the camera’s Web Media Manager after recording stops and periodically while idle. It queues new top-level BRAW, MOV, MP4, MXF and AVI files once two listings agree on size and modification time. Each job keeps its original folder. The tray count includes the active transfer. The folder button reveals the last copy in Finder.

Transfers use HTTP byte ranges or HTTPS on a secure connection. On a stalled standard HTTP connection, BM Remote also tries the camera’s anonymous FTP service using macOS curl. The camera must allow Web Media Manager access. A card with protected or disabled file access may still allow remote control.

The queue persists per camera address. Disabling Auto Transfer pauses queued copies and stops watching for new clips. Re-enabling resumes pending work. Interrupted downloads stay in hidden partial files until their byte count matches the camera listing. Keep the card mounted until the queue clears. Existing local files get a numbered sibling. BM Remote never deletes camera media.
