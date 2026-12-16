# Turbo Boost Controller for macOS

A Bash script to control Intel Turbo Boost on macOS using the `DisableTurboBoost.64bits.kext` kernel extension.

The script provides automatic control based on the laptop's power source, manually locked Turbo Boost states, and recovery after macOS resumes from sleep.

It uses [SleepWatcher](https://www.bernhard-baehr.de/), developed by Bernhard Baehr, to monitor sleep/wakeup and power-source events.

## Features

- **Automatic control:** Disables Turbo Boost on battery power and enables it when connected to AC power.
- **Manual override:** Locks Turbo Boost ON or OFF, regardless of the power source.
- **Sleep/wakeup recovery:** Reloads the KEXT after system wake to reapply the Turbo Boost disable command.
- **Power-source monitoring:** Automatically responds when the power adapter is connected or disconnected.
- **State awareness:** Checks whether the KEXT is loaded before performing normal load/unload operations.
- **Persistent settings:** Uses flag files in the user's home directory to remember manual overrides.
- **SleepWatcher integration:** Uses SleepWatcher to monitor wakeup and power-source events.
- **Passwordless KEXT operations:** Uses a restricted sudoers configuration to allow automated KEXT loading and unloading without interactive password prompts.

## How It Works

The script uses the `DisableTurboBoost.64bits.kext` kernel extension to disable Intel Turbo Boost.

| Turbo Boost | KEXT state | Action |
|---|---|---|
| Enabled | Unloaded | KEXT unloaded |
| Disabled | Loaded | KEXT loaded |

The KEXT disables Turbo Boost when it loads by modifying a CPU register.

**Important:** macOS may reset the CPU register during sleep. The KEXT can remain loaded even though Turbo Boost becomes enabled again.

The `wakeup` command addresses this by unloading and reloading the KEXT, forcing the disable operation to run again.

## Requirements

- macOS running on supported Intel hardware.
- Bash.
- `DisableTurboBoost.64bits.kext`.
- SleepWatcher 2.2.1 or later.
- Administrator privileges for initial configuration.
- A macOS configuration that permits loading the KEXT.

Apple Silicon Macs are not supported by this Intel-specific KEXT.

## Installation

Clone the repository:

```bash
git clone https://github.com/USERNAME/tb_ctl.git
cd tb_ctl
```

Ensure the directory structure is:

```text
tb_ctl/
├── tb_ctl.sh
└── kext/
    └── DisableTurboBoost.64bits.kext/
        └── Contents/
            └── Info.plist
```

Make the script executable:

```bash
chmod +x tb_ctl.sh
```

For simplicity, use a repository path without spaces.

The KEXT must have appropriate ownership, permissions, signing, and system approval for your macOS version.

## Usage

```bash
./tb_ctl.sh [auto|enabled|disabled|wakeup]
```

### Automatic Mode

```bash
./tb_ctl.sh
```

or:

```bash
./tb_ctl.sh auto
```

Automatic mode uses the laptop's current power source:

| Power source | Turbo Boost |
|---|---|
| Battery | Disabled |
| AC power | Enabled |

The `auto` argument removes any existing manual override files and restores automatic control.

### Enable Turbo Boost

```bash
./tb_ctl.sh enabled
```

Enables Turbo Boost and creates a persistent manual override.

Turbo Boost remains enabled regardless of whether the laptop is connected to AC power or running on battery.

### Disable Turbo Boost

```bash
./tb_ctl.sh disabled
```

Disables Turbo Boost and creates a persistent manual override.

Turbo Boost remains disabled regardless of the power source.

### Wakeup Recovery

```bash
./tb_ctl.sh wakeup
```

Reapplies the appropriate Turbo Boost state after macOS wakes from sleep.

The script determines the desired state using the following priority:

1. Manual override, if present.
2. Automatic control based on the current power source.

If Turbo Boost should be disabled, the script:

1. Checks whether the KEXT is loaded.
2. Unloads it if necessary.
3. Waits three seconds.
4. Loads the KEXT again.

Reloading the KEXT forces the CPU register modification to be applied again.

If Turbo Boost should be enabled, no action is necessary.

The `wakeup` command does not modify manual override settings.

## Passwordless KEXT Operations (sudoers)

SleepWatcher executes the event scripts automatically, without user interaction.

Since KEXT loading and unloading require administrator privileges, the controller needs a way to execute these two commands without requesting a password.

Rather than granting unrestricted passwordless sudo access, configure a dedicated sudoers rule that permits only the required KEXT operations.

### 1. Identify the installation paths

Determine the absolute path to the KEXT:

```bash
realpath ./kext/DisableTurboBoost.64bits.kext
```

For example:

```text
/Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext
```

Determine your macOS account's short username:

```bash
id -un
```

The examples below assume:

- Username: `USERNAME`
- KEXT path: `/Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext`

Replace these values with your actual paths.

### 2. Create a dedicated sudoers file

Use `visudo` to create the configuration:

```bash
sudo visudo -f /etc/sudoers.d/tb_ctl
```

Add the following:

```sudoers
# Turbo Boost Controller
# Allow passwordless loading/unloading of the specific KEXT.

Cmnd_Alias TB_CTL_KEXT = /sbin/kextload /Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext, \
                         /sbin/kextunload /Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext

USERNAME ALL=(root) NOPASSWD: TB_CTL_KEXT
```

Replace `USERNAME` with the actual account name and use the exact absolute KEXT path.

This configuration allows the specified user to execute only the two listed KEXT operations as root without a password.

It does not grant passwordless access to other sudo commands.

### 3. Set sudoers file permissions

Ensure the file has the required permissions:

```bash
sudo chmod 0440 /etc/sudoers.d/tb_ctl
```

Validate the sudoers configuration:

```bash
sudo visudo -c
```

### 4. Test passwordless execution

Test the permissions using:

```bash
sudo -n -l
```

Then test the KEXT commands individually as appropriate for the current KEXT state:

```bash
sudo -n /sbin/kextload \
    /Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext
```

and:

```bash
sudo -n /sbin/kextunload \
    /Users/USERNAME/tb_ctl/kext/DisableTurboBoost.64bits.kext
```

The `-n` option prevents sudo from requesting a password. If authorization is not configured correctly, the command fails immediately.

**Security note:** Loading a KEXT executes privileged kernel code. Only authorize a trusted KEXT bundle, and protect its contents against unauthorized modification.

### 5. Update the Bash script

The two KEXT operations in `tb_ctl.sh` should use `sudo -n`:

```bash
sudo -n /sbin/kextload "$KEXT"
```

```bash
sudo -n /sbin/kextunload "$KEXT"
```

Remove any `sudo -v` commands from the script.

This ensures that SleepWatcher can execute the controller without an interactive password prompt.

## Automatic Event Monitoring Using SleepWatcher

[SleepWatcher](https://www.bernhard-baehr.de/) is a command-line daemon developed by Bernhard Baehr. It monitors sleep, wakeup, and power-source events and executes user-defined shell scripts in response.

### 1. Install SleepWatcher

Using Homebrew:

```bash
brew install sleepwatcher
```

Alternatively, download SleepWatcher directly from:

https://www.bernhard-baehr.de/

### 2. Create the event scripts

SleepWatcher executes separate scripts for each monitored event.

Create the following three files in your home directory.

**Wakeup event:**

```bash
nano ~/.wakeup
```

Contents:

```bash
#!/bin/bash

# Reapply Turbo Boost settings after macOS wakes up.

TB_CTL="$HOME/path/to/tb_ctl/tb_ctl.sh"

"$TB_CTL" wakeup
```

**Power supply connected:**

```bash
nano ~/.plug
```

Contents:

```bash
#!/bin/bash

# AC power connected: enable Turbo Boost
# unless manually locked OFF.

TB_CTL="$HOME/path/to/tb_ctl/tb_ctl.sh"

"$TB_CTL"
```

**Power supply disconnected:**

```bash
nano ~/.unplug
```

Contents:

```bash
#!/bin/bash

# AC power disconnected: disable Turbo Boost
# unless manually locked ON.

TB_CTL="$HOME/path/to/tb_ctl/tb_ctl.sh"

"$TB_CTL"
```

Replace the paths with the actual location of the repository.

Make the scripts executable:

```bash
chmod +x ~/.wakeup ~/.plug ~/.unplug
```

The plug and unplug scripts intentionally invoke `tb_ctl.sh` without arguments. This preserves manual overrides.

### 3. Configure SleepWatcher

SleepWatcher must be started with all three event-monitoring options.

For testing:

```bash
"$(brew --prefix sleepwatcher)/sbin/sleepwatcher" \
    -V \
    -w "$HOME/.wakeup" \
    -P "$HOME/.plug" \
    -U "$HOME/.unplug"
```

| Option | Description |
|---|---|
| `-V` | Verbose logging |
| `-w` | Execute the wakeup script |
| `-P` | Execute the plug script when AC power is connected |
| `-U` | Execute the unplug script when AC power is disconnected |

### 4. Configure launchd

Determine the SleepWatcher executable path:

```bash
brew --prefix sleepwatcher
```

Typical paths:

- Apple Silicon: `/opt/homebrew/opt/sleepwatcher/sbin/sleepwatcher`
- Intel: `/usr/local/opt/sleepwatcher/sbin/sleepwatcher`

Create the LaunchAgents directory:

```bash
mkdir -p ~/Library/LaunchAgents
```

Create the configuration:

```bash
nano ~/Library/LaunchAgents/de.bernhard-baehr.sleepwatcher.plist
```

Contents:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC
  "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>

    <key>Label</key>
    <string>de.bernhard-baehr.sleepwatcher</string>

    <key>ProgramArguments</key>
    <array>
        <string>/opt/homebrew/opt/sleepwatcher/sbin/sleepwatcher</string>
        <string>-V</string>
        <string>-w</string>
        <string>/Users/USERNAME/.wakeup</string>
        <string>-P</string>
        <string>/Users/USERNAME/.plug</string>
        <string>-U</string>
        <string>/Users/USERNAME/.unplug</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>StandardOutPath</key>
    <string>/tmp/sleepwatcher.log</string>

    <key>StandardErrorPath</key>
    <string>/tmp/sleepwatcher.log</string>

</dict>
</plist>
```

Adjust the executable path and replace `USERNAME` with your macOS account's short username.

For Intel Macs, replace the executable path with:

```text
/usr/local/opt/sleepwatcher/sbin/sleepwatcher
```

Load the LaunchAgent:

```bash
launchctl bootstrap gui/$(id -u) \
    ~/Library/LaunchAgents/de.bernhard-baehr.sleepwatcher.plist
```

To restart it after making changes:

```bash
launchctl bootout gui/$(id -u) \
    ~/Library/LaunchAgents/de.bernhard-baehr.sleepwatcher.plist

launchctl bootstrap gui/$(id -u) \
    ~/Library/LaunchAgents/de.bernhard-baehr.sleepwatcher.plist
```

Do not also start the Homebrew SleepWatcher service, as this configuration already starts its own instance with the required event options.

### 5. Verify the integration

Check that SleepWatcher is running:

```bash
pgrep -fl sleepwatcher
```

Check its log:

```bash
tail -f /tmp/sleepwatcher.log
```

Test each event script manually:

```bash
~/.wakeup
~/.plug
~/.unplug
```

The plug and unplug scripts both evaluate the current power source and respect any manual override.

## Event and Override Behavior

| Operating mode | AC connected | AC disconnected | Wakeup |
|---|---|---|---|
| Automatic | Enable | Disable | Reapply current state |
| Locked enabled | Enable | Enable | No action |
| Locked disabled | Disable | Disable | Reload KEXT |

SleepWatcher only detects events. The controller determines the desired Turbo Boost state and applies it.

## Manual Override Files

The script uses two hidden files in the user's home directory:

| File | Purpose |
|---|---|
| `~/.turbo_boost_enabled` | Locks Turbo Boost ON |
| `~/.turbo_boost_disabled` | Locks Turbo Boost OFF |

If both files exist, the script treats the configuration as invalid and falls back to automatic mode.

Running:

```bash
./tb_ctl.sh auto
```

removes both files and restores automatic control.

## Troubleshooting

### KEXT fails to load

Verify that:

- The KEXT exists in the expected directory.
- The KEXT has valid ownership and permissions.
- The KEXT is properly signed, if required.
- macOS security settings permit loading the extension.
- The system has approved the extension where required.

### sudo requests a password

Verify that:

- The sudoers file exists at `/etc/sudoers.d/tb_ctl`.
- The username and KEXT path match the actual installation.
- The sudoers file has permissions `0440`.
- `sudo visudo -c` reports no syntax errors.
- The script uses `sudo -n` rather than `sudo -v`.

Test authorization:

```bash
sudo -n -l
```

### Turbo Boost becomes enabled after sleep

Execute:

```bash
./tb_ctl.sh wakeup
```

If Turbo Boost is supposed to be disabled, the script reloads the KEXT to reapply the CPU register modification.

### Power-source changes are not detected

Verify that:

- SleepWatcher is running.
- The LaunchAgent contains both `-P` and `-U`.
- `~/.plug` and `~/.unplug` exist and are executable.
- The paths in the LaunchAgent are correct.

Check the service:

```bash
launchctl print gui/$(id -u)/de.bernhard-baehr.sleepwatcher
```

Review the log:

```bash
tail -f /tmp/sleepwatcher.log
```

### Check whether the KEXT is loaded

```bash
kextstat -l
```

This checks the KEXT's loaded state, not the actual Turbo Boost register state.

## Limitations

- This project is intended for Intel-based Macs.
- KEXT loading is subject to macOS security restrictions.
- KEXT loaded status does not guarantee that Turbo Boost is currently disabled.
- Automatic power-source changes depend on SleepWatcher detecting the corresponding events.
- SleepWatcher must be running to detect wakeup and power-source events.
- Automated KEXT operations require the restricted sudoers configuration described above.

## Credits

- **SleepWatcher:** Developed by [Bernhard Baehr](https://www.bernhard-baehr.de/).
- **SleepWatcher documentation and source:** Available on the developer's website.

## License

Specify the license for this project here (for example, MIT).

Check the licensing terms of the KEXT separately.

## Disclaimer

This software modifies CPU behavior through a kernel extension. Use it at your own risk.

The author is not responsible for system instability, hardware issues, data loss, or other consequences resulting from the use of this software.