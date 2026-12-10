#!/bin/bash
set -euo pipefail

# Default values for resource limits and log settings.
# These can be overridden when running the script.
LOGFILE=${LOGFILE:-$HOME/logs/health-$(date +%F).log}
CPU_MAX=${CPU_MAX:-80}
MEM_MAX=${MEM_MAX:-80}
DISK_MAX=${DISK_MAX:-80}
RETAIN_DAYS=${RETAIN_DAYS:-7}

# Runs whenever the script exits.
# If something fails, record the exit code in the log.
cleanup_exit() {
    local rc=$?
    [ "$rc" -ne 0 ] && log ERROR "Script exited with code $rc"
    exit "$rc"
}
trap cleanup_exit EXIT

# Create the log directory if it doesn't already exist.
# This prevents errors when writing to the log file.
mkdir -p "$(dirname "$LOGFILE")"

# Adds a timestamp and log level to each message.
# tee displays the message in the terminal and saves it to the log file.
log(){
    local level=$1
    shift
    echo "$(date '+%F %T') [$level] $*" | tee -a "$LOGFILE"
}

# Logs a resource warning when a usage limit is exceeded.
alert(){
    local msg="$1"
    log ERROR "ALERT: $msg"
}

# Compares the current resource usage with its configured limit.
# Logs an alert if usage is above the limit; otherwise, logs it as normal.
check(){
    local name="$1" value="$2" max="$3"

    if [ "$value" -gt "$max" ]; then 
        alert "$name at ${value}% (limit ${max}%)"
    else 
        log INFO "$name is fine at ${value}%"
    fi
}