<p align="center">
  <img src="docs/hero.jpg" alt="Double Shot: keeps your Mac awake, with the lid closed too, and for as long as your AI agents are working">
</p>

<p align="center">
  <a href="https://github.com/noahelhadedy/double-shot/releases/latest"><b>Download</b></a>
  &nbsp;·&nbsp;
  <code>brew install --cask noahelhadedy/tap/double-shot</code>
</p>

<p align="center">
  Made by <a href="https://noahelhadedy.com"><b>Noah Elhadedy</b></a>
</p>

---

## Why

You start a long Claude Code or Codex run, close the lid, put the Mac in your bag, and the work stops. Without an external display, macOS sleeps the moment the lid closes. `caffeinate` and most keep-awake apps only stop *idle* sleep, and the ones that handle a closed lid don't know when your agents are done.

I made Double Shot to handle both:

- **Stays awake while your agents work.** It notices when Claude Code, Codex, Gemini CLI, Cursor Agent, Copilot CLI, OpenCode, Amp, Aider or Muse Code are actually working, not just open. Background runs like `claude -p`, `codex exec` or `muse exec` count until they end. Built your own agent, with LangChain or a script? Add its name in Settings and it counts too. A few minutes after everything is quiet, your Mac sleeps like normal again. No setup, no hooks.
- **Keeps going with the lid closed.** After a one-time admin password, close the lid and the work carries on, on battery too. When it's done, Double Shot puts the Mac to sleep for you.
- **Looks after the Mac.** A closed Mac in a bag can't cool down, so Double Shot stops at the first warm level, turns the dark display fully off, switches on Low Power Mode on battery, and lets go when the battery gets low.

It still does the simple thing too: keep your Mac awake for a while, or until you turn it off. And it does two things for your screen: extra brightness past 100% on MacBook Pro XDR displays, and turning the Mac's own screen off while you work on a monitor.

## Using it

<p align="center">
  <img src="docs/demo.gif" width="412" alt="The panel: a click fills the two glasses with coffee and keeps the Mac awake, then 2 hours is picked, extra brightness is dragged up and back, and another click empties the glasses">
</p>

**Click the cup** in the menu bar to keep your Mac awake. Click it again to let it sleep.

**Right click the cup** for everything else:

- **The two glasses.** They are the on and off button. Full means awake, empty means off. Pick a time and the coffee goes down as the time runs out.
- **How long.** 30 minutes, 1 hour, 2 hours, 5 hours, or ∞ for until you turn it off.
- **Extra brightness.** Drag to go from 100% up to 160%. Drag all the way left to turn it off. Only on Macs with an XDR display.
- **Screen off.** Turns the Mac's own screen off while a monitor is connected. It comes back when you unplug the monitor.
- **Lid closed.** Keeps working when the lid is shut. Needs a [one-time setup](#lid-closed-mode).
- **AI agents.** Stays awake by itself while your agents work.
- **The gear.** Settings and Quit. Sleep Now shows up here while Double Shot is keeping a closed Mac awake, because Apple menu > Sleep does nothing then.

## First run

The first time you open it, one small window asks for three things: open at login, stay awake while AI agents work, and keep going with the lid closed. Turn on what you want and click Start. You can change all of it later, and see this window again from Settings > About.

<p align="center">
  <img src="docs/welcome.png" width="440" alt="The welcome window with three choices: open at login, stay awake while AI agents work, keep going with the lid closed">
</p>

## Install

With [Homebrew](https://brew.sh), one line and it's ready to open:

```sh
brew install --cask noahelhadedy/tap/double-shot
```

Or by hand:

1. Download `DoubleShot-x.y.z.zip` from [Releases](https://github.com/noahelhadedy/double-shot/releases/latest) and unzip it.
2. Move **Double Shot.app** to your Applications folder.
3. Open it. The app isn't notarized by Apple yet, so the first time macOS says it "could not verify Double Shot is free of malware". Click **Done**, not Move to Trash. Then go to **System Settings > Privacy & Security**, scroll down, click **Open Anyway** and enter your password. Downloads from the browser need this again for each new version (the Homebrew cask clears the quarantine flag for you). Or run:

   ```sh
   xattr -dr com.apple.quarantine "/Applications/Double Shot.app"
   ```

### Lid closed mode

macOS has no public switch for "don't sleep when the lid closes". The only way is `pmset disablesleep`, which needs root. So the first time, Double Shot asks for your password once (Settings > Lid Closed > Allow) and adds one rule to `/etc/sudoers.d/doubleshot`. The rule lets your user run exactly these four commands without a password, nothing else:

```
/usr/bin/pmset -a disablesleep 1
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -b lowpowermode 1
/usr/bin/pmset -b lowpowermode 0
```

Low Power Mode is only changed for battery power, so your settings for the power adapter stay as they are.

With an external display connected, a closed lid is a normal desk setup, so the lid rules (display off, Low Power Mode, heat cutoff, sleep when done) step aside.

### Safety

- If Double Shot crashes or is force quit while it holds the lid, a small watchdog it left running turns sleep back on within a few seconds.
- The next time it opens, it also undoes anything an earlier run left behind.
- Heat: it stops when the Mac gets hot, and at the first warm level when the lid is closed in a bag.
- Battery: it stops at 20% on battery by default. Change it in Settings > General.
- Extra brightness pauses when the Mac is hot or the battery is low.
- Updates: once a day it asks GitHub whether a newer version is out, and tells you in the gear menu. It's a plain request with no personal data. Turn it off in Settings > General.

## If your Mac won't sleep

Check whether sleep is disabled:

```sh
pmset -g | grep -i sleepdisabled
```

If it says `1`, turn sleep back on:

```sh
sudo pmset -a disablesleep 0
```

If Low Power Mode stayed on, run `sudo pmset -b lowpowermode 0`.

## Uninstall

1. Open Double Shot, go to **Settings > Lid Closed** and click **Remove**. This removes the sudoers rule and turns sleep back on.
2. In **Settings > General**, turn off **Open at login**.
3. Quit Double Shot and move it to the Trash, or with Homebrew run `brew uninstall --cask --zap double-shot`.

If you already deleted the app, clean up by hand:

```sh
sudo rm -f /etc/sudoers.d/doubleshot
sudo pmset -a disablesleep 0
sudo pmset -b lowpowermode 0
rm -rf ~/Library/Application\ Support/DoubleShot
defaults delete com.noahelhadedy.DoubleShot
```

## How agent detection works

No hooks and nothing to set up per tool. Every 10 seconds Double Shot looks for known agent processes and judges each session on its own:

- A one-shot background run (`claude -p`, `codex exec`, `muse exec`, `gemini -p` and the like) counts as working for as long as it runs, even while it waits on the model. If it shows no sign of life of its own for 20 minutes, it's treated as stuck.
- Any other session counts as working when, since the last check, it used real CPU itself or through the tool calls it started, or a tool call it started is still running (up to 30 minutes). Its MCP servers, browsers and language servers are left out.
- A session also counts as working for 90 seconds after its session log changes (`~/.claude/projects`, `~/.codex/sessions`, `~/.gemini/tmp` and so on, watched with FSEvents). Claude Code keeps one log folder per project, so each Claude session only counts its own writes. For the other agents a write counts for all their sessions.
- A Claude Code session also counts while it thinks. When the last message in its log is still waiting for an answer, Claude is working on it, even if nothing moves for minutes (up to 30). Double Shot looks at the end of the log on your Mac to see this, and nothing is kept or sent anywhere.

A session sitting at the prompt, or waiting for you to approve something, does none of this, so it lets your Mac sleep. When everything has been quiet for the grace period (3 minutes by default), Double Shot lets go. Turning it off by hand during a run is respected until the agents go quiet.

Cursor Agent means the `cursor-agent` command line tool. The agent inside the Cursor editor isn't detected.

OpenCode means the `opencode` command line tool and the OpenCode desktop app. The app runs one server for all its sessions, so they count as a single session.

### Your own agents

Built your own agent, with LangChain or a plain script? Add its script or command name in Settings > AI Agents > Your own agents, like `my_agent.py` or just `my_agent`. Double Shot finds it however it's started (`python my_agent.py`, `uv run my_agent.py`, `node my_agent.js`, `python -m my_agent`, or a binary with that name) and keeps the Mac awake for as long as it runs, lid closed too. These agents keep no logs Double Shot could read, and one waiting on its model barely uses CPU, so they count until they exit instead of going by activity.

Want another agent supported out of the box? Add it to [`AgentKind.swift`](Sources/DoubleShot/Agents/AgentKind.swift) and open a pull request.

## Automation

```sh
open -g "doubleshot://on?minutes=30"   # on for 30 minutes
open -g "doubleshot://on"              # on until you turn it off
open -g "doubleshot://off"
open -g "doubleshot://toggle"
open -g "doubleshot://panel"           # open the panel
open -g "doubleshot://settings"        # open Settings
open -g "doubleshot://welcome"         # show the welcome again
```

## Build from source

Needs macOS 14 or later and Xcode 16 or later, selected with `sudo xcode-select -s /Applications/Xcode.app`.

```sh
git clone https://github.com/noahelhadedy/double-shot.git
cd double-shot
scripts/build-app.sh          # builds dist/Double Shot.app (Apple Silicon + Intel) and a zip
```

Quit the installed app before running a development build, since only one copy runs at a time. For quick runs: `swift run`. Logs:

```sh
log stream --predicate 'subsystem == "com.noahelhadedy.DoubleShot"'
```

`scripts/icon/build.py` makes the app icon and `scripts/icon/glasses.py` makes the glasses in the panel. Both need Pillow and NumPy (`pip3 install pillow numpy`).

## Made by

Double Shot is designed and built by **[Noah Elhadedy](https://noahelhadedy.com)**, a product designer. If it saved one of your runs, a star helps other people find it.

## Credits

The menu bar cup is from [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) by Marcel Dierkes (MIT). Double Shot is also inspired by that app and by [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) by William Gustafson. The rest of the code is its own, written in Swift.

## License

[MIT](LICENSE) © 2026 [Noah Elhadedy](https://noahelhadedy.com)
