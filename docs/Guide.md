# SnepShot

SnepShot is a local macOS 15+ menu bar app for screenshots, annotations, pinned images, screen recordings and GIFs.

## Build from source

With Xcode 26 or later or its Command Line Tools installed, run these commands from the repository root.

```sh
make install
open ~/Applications/SnepShot.app
```

`make install` builds and signs the app locally, then installs it in `~/Applications`. Use `make run` to install and launch in one step.

The first local build creates a self-signed code signing identity named **SnepShot Local Code Signing** in your login Keychain. Keep that identity on this Mac. The build stores its public fingerprint in `~/Library/Application Support/SnepShot/Signing/identity`. Future updates check the certificate and bundle identifier before replacing the installed app. The install stops if those checks fail. Switching from an older ad hoc build can require one last macOS approval.

The build generates the macOS app icon at each resolution from `Resources/AppIcon.png` and packages the images in `Snap.icns`. Installation refreshes the app’s registration. If System Settings was open during an icon change, quit and reopen it to refresh its cached icon.

The camera icon in the menu bar opens the capture menu. If you need to grant screen access, click **Allow Access…** in **Settings → General** and enable SnepShot in **System Settings → Privacy & Security → Screen & System Audio Recording**. Quit and reopen SnepShot if macOS asks.

## Package a release

Run `make release` to build `.build/SnepShot.zip` for Apple silicon and Intel. Release builds use an ad hoc signature and are not notarized. Local builds use the persistent signing identity described above.

## Shortcuts

| Action | Default |
| --- | --- |
| Capture Fullscreen | ⇧⌘3 |
| Capture Area | ⇧⌘4 |
| Capture Window | ⇧⌘5 |
| Record Screen | ⇧⌘R |
| Stop Recording | ⇧⌘. |
| Capture History | ⇧⌘H |

If macOS reserves a shortcut, SnepShot lists the conflict and leaves the menu action available. Click **Open Keyboard Shortcuts…**, select **Screenshots** in the sidebar, and disable the named entry. For ⇧⌘5 the entry is **Screenshot and recording options**. macOS may reserve ⇧⌘6 without displaying a setting for it. SnepShot retries when you return. To choose a different shortcut, go to **Settings → Shortcuts** and press ⌘ or ⇧⌘ with a key. **Retry** checks the keys again.

## Capture and record

- **Capture Area** lets you drag a rectangle. Press Space to switch between area and window capture. Press A before releasing the mouse to adjust the rectangle, then press Return to capture. Press Esc to cancel.
- **Capture Window** lets you choose a window. Press S to toggle the shadow for that capture.
- **Scrolling Capture** stitches a long page into one image. Select the scrolling content and scroll steadily in one direction, then click **Finish**. For chat history, start at the newest message and scroll up. Keep some text or other detail visible between frames. If prompted to reconnect, scroll back until the size starts updating again.
- Choose **Record Screen**, select a region, then choose **Video** or **GIF** and click **Record**. Use the floating controls to pause or stop. Open the recording to trim it, change speed, or export MP4 or GIF.

Camera and microphone access are optional. Showing keyboard shortcuts in recordings requires Input Monitoring permission.

## Quick Access

Quick Access fills each thumbnail with the center of the capture. **Copy**, **Save**, pinning, editing, and dragging use the entire file. Hover over an image to copy, save, pin, or annotate it. Click the ellipsis or right-click for more actions. Video and GIF previews have playback and editing controls.

Drag a capture into another app or swipe sideways to close it. Hold Shift while dragging to keep it in the tray, or Shift-click **Save** to choose a destination. Use **Settings → Quick Access** to adjust the size, position, and auto-close behavior. Restore a dismissed capture from **Capture History**.

## Edit and save

Click a thumbnail to annotate. Add arrows, text, and numbered markers, or crop and resize. Right-click **Crop & Resize** to rotate or flip an image. Press **B** to change the background and aspect ratio. Use **⌘P** to pin an image above other windows. **Pinned Screenshots** appears in the menu while you have active pins.

Click an annotation with any drawing tool to edit its thickness, color or style. Click text to place the caret, or drag to move the text box. When the pen or highlighter is locked, dragging draws over annotations. Press **V** to switch to the selection tool. Drag the middle handle of a curved or double arrow to bend it. The highlighter recognizes words on your Mac and can highlight one with a click. Drag away from text to draw a freehand highlight.

To open a clipboard image in a new editor, open the menu bar camera and press **⌘V**.

In the annotation editor, press **⌘V** to paste an image at its original size below the current screenshot. The canvas expands as you paste more images, stacking them vertically. Open **Add Screenshot** (**I**) to take a screenshot (**⇧⌘I**), paste from the clipboard, or choose a file (**⌘I**).

Drag a pasted image to move it or drag a corner to resize it proportionally. With the image selected, press **⌘C** to copy it or **⌘X** to cut it. Both put the image on the clipboard at its original size, even after resizing. To include annotations and redactions, press **⇧⌘C** to copy the entire composition. **⌘C** on a selected image copies its original pixels, including anything covered by other layers.

Use **⌘J** to save an editable `.snepshot` project. Projects retain the original image beneath edits. Reopen a project from Finder. For a flattened image, choose **Save As…** (⇧⌘S) or **Quick Save** (⇧⌘E).

## Local storage

SnepShot uses App Sandbox without network client or server entitlements. It copies to the local clipboard and accepts local files. Choose a local folder on first save or in **Settings → General**, where you can set PNG or JPEG. SnepShot remembers the folder using a security-scoped bookmark.

New captures and suggested filenames for images and projects use the **SnepShot** prefix by default. Change it in **Settings → General → Filename prefix**.

Capture History is stored separately on this Mac. By default, SnepShot moves history entries older than seven days to the Trash at launch. Saved copies stay in the folder you chose.

## Test

Run `make test` in a logged-in macOS desktop session to check scrolling capture, sandbox network restrictions, menu layout, shortcut handling, local saving, image editing, project round-trips, overlays, pins and media export. Use `make check` to type-check the app with warnings treated as errors.

Run `make test-editor` to exercise annotation menus, the color palette, project persistence, crop and resize controls, and backgrounds with generated images.

Run `make test-paste` to check clipboard operations, image placement, resizing, undo, project saving and reopening, and Retina export.

Run `make test-capture` to compare the saved PNG with a native macOS capture of a generated test window, with and without its shadow. The test compares every pixel in sRGB and skips when the test runner lacks screen recording permission.

Run `make test-recording` to capture only a generated test app. It plays a quiet reference tone, records two clips with system audio, checks both halves of the joined MP4 for nonzero samples, and verifies animated GIF output. It leaves the microphone off.

Run `make test-menu` to render the native menu in both appearances and check icon visibility and size. Run `make test-signing` to verify that two different binaries satisfy each other’s macOS signing requirements.
