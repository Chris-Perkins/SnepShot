# <img src="Resources/AppIcon.png" width="40" align="top" alt=""> SnepShot

Capture, annotate, and pin screenshots from your Mac’s menu bar, or record your screen as an MP4 or GIF. SnepShot works entirely offline.

## Install on macOS 15 or later

1. Run the following command
  ```sh
  (d=$(mktemp -d) && git clone --depth 1 https://github.com/Chris-Perkins/SnepShot.git "$d" && make -C "$d" run)
  ```
2. Allow SnepShot in **System Settings → Privacy & Security → Screen & System Audio Recording**.

## Screenshots and annotation

![Selecting a running chart, drawing an arrow to Saturday’s distance, and copying the annotated screenshot](docs/demo.gif)

## Screen recording

![Recording a weather forecast and reviewing the clip in Quick Access](docs/recording.gif)
