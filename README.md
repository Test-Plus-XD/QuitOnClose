# QuitOnClose

A small macOS background app that quits an application when you close its last window with the red button. It replaces RedQuits and adds an exclusion list that works. Grammarly Desktop is excluded by default.

## Install

```sh
make install
```

This builds the app, copies it to `~/Applications`, starts it, and sets it to start at every login. It needs the Xcode Command Line Tools.

macOS then asks for Accessibility permission. Turn on **QuitOnClose** in **System Settings → Privacy & Security → Accessibility**; there is no need to restart it.

Turn RedQuits off as well, or it will carry on quitting excluded apps.

## Exclude an app

Add its bundle identifier to `~/Library/Application Support/QuitOnClose/exclusions.txt`, one per line. Changes apply on the next click. To find an identifier:

```sh
osascript -e 'id of app "Grammarly Desktop"'
```

Helper apps stored inside an excluded app are excluded too. Finder is always excluded.

## Behaviour

- Only the red button counts. Closing a window with ⌘W never quits the app.
- An app quits only when one window with a single tab is left. If that window has several tabs, the app keeps running, although the window and its tabs still close.
- The app quits only after the window has really closed, so cancelling a save prompt keeps it running.
- If the window is still open after 60 seconds, the click is ignored.
- Windows on another desktop or in full screen may not be counted, because macOS does not always report them.

## Other commands

| Command | Purpose |
| --- | --- |
| `make test` | Run the checks |
| `make uninstall` | Stop and remove the app, keeping your exclusion list |
| `make clean` | Delete the build output |

To see what it has been doing:

```sh
/usr/bin/log show --last 10m --predicate 'subsystem == "local.quit-on-close"'
```

The build is signed with your Apple Development certificate if you have one, so Accessibility permission carries over between rebuilds. Without one it is signed locally, and macOS asks for permission again after each rebuild. To use a different certificate: `make install SIGNING_IDENTITY="Certificate Name"`.

If closing windows does nothing, check that **QuitOnClose** is turned on under Accessibility. The log shows `Monitoring started` once it has permission.
