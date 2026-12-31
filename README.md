# <img src="Resources/AppIcon.png" width="40" align="top" alt=""> SnepShot

Capture, annotate, and pin screenshots from your Mac’s menu bar, or record your screen as an MP4 or GIF. SnepShot works entirely offline.

## Install on macOS 15 or later

1. Download [SnepShot.zip](https://github.com/Chris-Perkins/SnepShot/releases/latest/download/SnepShot.zip), unzip it, drag SnepShot to Applications, and open it.
2. SnepShot isn’t notarized by Apple. If macOS blocks it and you trust this download, go to **System Settings → Privacy & Security** and click **Open Anyway** beside SnepShot. [Apple’s guidance](https://support.apple.com/en-us/102445)
3. Allow SnepShot in **System Settings → Privacy & Security → Screen & System Audio Recording**.

<details>
<summary>Build and install locally with one Terminal command</summary>

This builds the latest source and opens SnepShot from `~/Applications`. It creates a signing identity in your login Keychain and reuses it for updates. If prompted, install Apple’s free Command Line Tools and run the command again.

```sh
(d=$(mktemp -d) && git clone --depth 1 https://github.com/Chris-Perkins/SnepShot.git "$d" && make -C "$d" run)
```

</details>

## Screenshots and annotation

![Selecting a running chart, drawing an arrow to Saturday’s distance, and copying the annotated screenshot](docs/demo.gif)

## Screen recording

![Recording a weather forecast and reviewing the clip in Quick Access](docs/recording.gif)
