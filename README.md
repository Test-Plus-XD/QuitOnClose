# QuitOnClose

A tiny macOS background app that:

- quits an app when you close its last window with the red button
- reopens an app in full screen if that is how you last used it

## Install

Needs macOS 13 or later and the Xcode Command Line Tools.

```sh
make install
```

Then turn on **QuitOnClose** in **System Settings → Privacy & Security → Accessibility**. It starts at every login.

## Keep an app running

Add its bundle identifier to `~/Library/Application Support/QuitOnClose/exclusions.txt`, one per line. To find it:

```sh
osascript -e 'id of app "App Name"'
```

Finder is always kept running, and Grammarly Desktop is on the list by default. Windows with several tabs never quit their app.

## Uninstall

```sh
make uninstall
```

Everything stays on your Mac. The app never uses the network.

## Licence

[MIT](LICENSE)
