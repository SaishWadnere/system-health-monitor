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


collect() {
    # Get disk usage of the root partition and remove the % sign.
    DISK=$(df -h / | awk 'NR==2 {gsub(/%/, "", $5); print $5}')

    local load
    local cores

    if [ "$(uname -s)" = "Darwin" ]; then
        # macOS reports memory in pages, so calculate usage from vm_stat.
        MEM=$(vm_stat | awk '
            /page size of/ {ps=$8}
            /Pages free/ {free=$3}
            /Pages active/ {active=$3}
            /Pages inactive/ {inactive=$3}
            /Pages speculative/ {spec=$3}
            /Pages wired down/ {wired=$4}
            END {
                gsub(/\./,"",free); gsub(/\./,"",active);
                gsub(/\./,"",inactive); gsub(/\./,"",spec);
                gsub(/\./,"",wired);
                used=active+wired
                total=free+active+inactive+spec+wired
                if (total>0) printf "%.0f", used/total*100
                else print 0
            }')

        # Get the 1-minute load average and number of CPU cores.
        load=$(sysctl -n vm.loadavg | awk '{print $2}')
        cores=$(sysctl -n hw.ncpu)
    else
        # Linux provides memory usage directly through the free command.
        MEM=$(free | awk '/Mem/ {printf "%.0f", $3/$2*100}')

        load=$(awk '{print $1}' /proc/loadavg)
        cores=$(nproc)
    fi

    # Normalize system load against the available CPU cores.
    CPU=$(awk -v l="$load" -v c="$cores" 'BEGIN {printf "%.0f" , (l/c)*100}')
}

prune_logs() {
    local dir ; dir=$(dirname "$LOGFILE")

    # Remove old log files from the log directory.
    find "$dir" -maxdepth 1 -name '*.log' -mtime +"$RETAIN_DAYS" -delete 2>/dev/null || true

    log INFO "pruned logs older than ${RETAIN_DAYS} days in $dir"
}

main() {
    log INFO "HEALTH CHECK STARTED"

    # Collect the latest system metrics before checking thresholds.
    collect

    check CPU "$CPU" "$CPU_MAX"
    check DISK "$DISK" "$DISK_MAX"
    check MEM "$MEM" "$MEM_MAX"

    prune_logs

    log INFO "HEALTH CHECK COMPLETED"
}

main "$@"
