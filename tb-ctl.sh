
#!/usr/bin/env bash

# tb_ctl.sh
#
# Usage:
#   tb_ctl.sh [auto|enabled|disabled|wakeup]
#
# auto:
#   Battery -> Disable Turbo Boost (load KEXT)
#   AC      -> Enable Turbo Boost (unload KEXT)
#
# enabled:
#   Lock Turbo Boost ON.
#
# disabled:
#   Lock Turbo Boost OFF.
#
# wakeup:
#   Reapply Turbo Boost OFF after system wake.
#   If disabled is required and KEXT is loaded:
#       unload -> wait -> load
#
# No argument:
#   Respect override files, otherwise use automatic mode.
#
#
#Command	Behavior
#tb_ctl.sh				Respect override files; otherwise determine state from power source.
#tb_ctl.sh auto			Remove overrides and apply automatic control.
#tb_ctl.sh enabled		Lock Turbo Boost enabled.
#tb_ctl.sh disabled		Lock Turbo Boost disabled.
#tb_ctl.sh wakeup		Reapply the disabled state if required, without changing override files.


set -u

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

KEXT="$DIR/kext/DisableTurboBoost.64bits.kext"

FLAG_ENABLED="$HOME/.turbo_boost_enabled"
FLAG_DISABLED="$HOME/.turbo_boost_disabled"

SLEEP_TIME=3

KEXT_ID=$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleIdentifier" \
    "$KEXT/Contents/Info.plist" 2>/dev/null) || {
        echo "ERROR: Cannot read KEXT bundle identifier."
        exit 1
    }

# ------------------------------------------------------------
# Utility functions
# ------------------------------------------------------------

log() {
    echo "[$(date '+%H:%M:%S')] $*"
}

set_auto_turbo_boost() {
    rm -f "$FLAG_ENABLED" "$FLAG_DISABLED"
    log "Automatic Turbo Boost control enabled."
}

is_kext_loaded() {
    /usr/sbin/kextstat -l 2>/dev/null |
        grep -Fq -- "$KEXT_ID"
}

# ------------------------------------------------------------
# Determine desired Turbo Boost state
#
# Output:
#   enabled  = Turbo Boost should be ON
#   disabled = Turbo Boost should be OFF
#
# Priority:
#   1. Valid override file
#   2. Automatic control based on power source
#
# If both override files exist, use automatic mode.
# ------------------------------------------------------------

get_desired_state() {

    if [[ -f "$FLAG_ENABLED" && -f "$FLAG_DISABLED" ]]; then
        log "WARNING: Both override files exist. Using automatic mode." >&2

    elif [[ -f "$FLAG_ENABLED" ]]; then
        echo "enabled"
        return 0

    elif [[ -f "$FLAG_DISABLED" ]]; then
        echo "disabled"
        return 0
    fi

    local battery_status

    battery_status="$(pmset -g batt 2>/dev/null)" || {
        log "ERROR: Unable to determine power source." >&2
        return 1
    }

    if [[ "$battery_status" == *"Battery Power"* ]]; then
        echo "disabled"

    elif [[ "$battery_status" == *"AC Power"* ]]; then
        echo "enabled"

    else
        log "ERROR: Unable to identify power source." >&2
        return 1
    fi
}

# ------------------------------------------------------------
# Turbo Boost control
# ------------------------------------------------------------

set_turbo_boost() {

    local state="$1"

    if [[ "$state" == "disabled" ]]; then

        # Turbo Boost OFF = KEXT loaded.

        if is_kext_loaded; then
            log "Turbo Boost is already disabled (KEXT loaded)."
            return 0
        fi

        log "Loading KEXT to disable Turbo Boost..."

        sudo /sbin/kextload "$KEXT" || {
            log "ERROR: Failed to load KEXT."
            return 1
        }

        log "KEXT loaded."

    else

        # Turbo Boost ON = KEXT unloaded.

        if ! is_kext_loaded; then
            log "Turbo Boost is already enabled (KEXT unloaded)."
            return 0
        fi

        log "Unloading KEXT to enable Turbo Boost..."

        sudo /sbin/kextunload "$KEXT" || {
            log "ERROR: Failed to unload KEXT."
            return 1
        }

        log "KEXT unloaded."
    fi
}

# ------------------------------------------------------------
# Wakeup recovery
#
# The CPU register may have been reset during sleep.
# Reloading the KEXT reapplies the Turbo Boost disable command.
# ------------------------------------------------------------

wakeup_turbo_boost() {

    local state

    state="$(get_desired_state)" || return 1

    # After wakeup, the CPU register may no longer reflect
    # the state originally established by the loaded KEXT.
    # Always unload it first, if necessary.

    if is_kext_loaded; then

        log "Wakeup: Unloading KEXT to reset its state..."

        sudo -n /sbin/kextunload "$KEXT" || {
            log "ERROR: Failed to unload KEXT."
            return 1
        }
    fi

    if [[ "$state" == "enabled" ]]; then
        log "Wakeup: Turbo Boost should be enabled. No reload required."
        return 0
    fi

    log "Wakeup: Turbo Boost should be disabled."
    log "Waiting ${SLEEP_TIME} seconds..."
    sleep "$SLEEP_TIME"

    log "Loading KEXT to reapply Turbo Boost disable..."

    sudo -n /sbin/kextload "$KEXT" || {
        log "ERROR: Failed to load KEXT."
        return 1
    }

    log "Wakeup recovery completed. Turbo Boost disable reapplied."
}

# ------------------------------------------------------------
# Lock Turbo Boost state
# ------------------------------------------------------------

set_lock_turbo_boost() {

    local state="$1"

    # Remove previous override files.
    rm -f "$FLAG_ENABLED" "$FLAG_DISABLED"

    # Create new override.
    touch "$HOME/.turbo_boost_$state" || {
        log "ERROR: Cannot create override file."
        return 1
    }

    log "Turbo Boost manually locked: $state"

    set_turbo_boost "$state"
}

# ------------------------------------------------------------
# Automatic control
# ------------------------------------------------------------

auto_turbo_boost() {

    local state

    state="$(get_desired_state)" || return 1

    if [[ "$state" == "disabled" ]]; then
        log "Running on battery. Disabling Turbo Boost..."
    else
        log "Connected to AC power. Enabling Turbo Boost..."
    fi

    set_turbo_boost "$state"
}

# ------------------------------------------------------------
# Main
# ------------------------------------------------------------

if [[ ! -d "$KEXT" ]]; then
    log "ERROR: KEXT not found: $KEXT"
    exit 1
fi

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [auto|enabled|disabled|wakeup]"
    exit 1
fi

cmd="${1:-}"

case "$cmd" in

    auto)
        set_auto_turbo_boost || exit 1
        auto_turbo_boost
        ;;

    enabled|disabled)
        set_lock_turbo_boost "$cmd"
        ;;

    wakeup)
        wakeup_turbo_boost
        ;;

    "")
        # No argument: honor existing override files.
        auto_turbo_boost
        ;;

    *)
        echo "Invalid argument: $cmd"
        echo "Usage: $0 [auto|enabled|disabled|wakeup]"
        exit 1
        ;;

esac

exit $?
