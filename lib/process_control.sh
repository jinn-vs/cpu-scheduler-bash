#!/bin/bash
# ============================================================
#  process_control.sh - Creating and controlling real processes
#  Author : Muhammad Ali Qamer
#
#  Functions used by every scheduling algorithm:
#    launch_jobs      start every job as a paused background process
#    run_slice        give one job the CPU (SIGCONT) for a time slice
#    idle_until       CPU idle until a given time
#    cleanup_jobs     stop and collect every job (no zombies/orphans)
#
#  Run-time arrays (index = job number):
#    JOB_PID[i]       process id
#    JOB_FIRST[i]     time the job first got the CPU (ms)
#    JOB_FINISH[i]    time the job finished (ms)
#    JOB_DONE[i]      1 when finished
#    JOB_READY_AT[i]  job is waiting for I/O until this time (ms)
#    JOB_RAN[i]       total time the job has been given the CPU (ms)
#    JOB_LAST[i]      last time the job left the CPU or arrived (ms)
# ============================================================

POLL=0.02            # how often the running job is checked (seconds)
BLOCK_WAIT_MS=200    # time a job that went to sleep is treated as "waiting for I/O"

JOB_PID=(); JOB_FIRST=(); JOB_FINISH=(); JOB_DONE=(); JOB_READY_AT=(); JOB_RAN=(); JOB_LAST=()
DONE_COUNT=0
T0=0                 # time the run started (ms since 1970)
REL=0                # current time relative to T0 (ms)

# ---------- time ----------
# Sets NOW to the current time in milliseconds.
now_ms() {
    if [[ -n ${EPOCHREALTIME:-} ]]; then
        local t=${EPOCHREALTIME/[.,]/}
        NOW=$(( 10#$t / 1000 ))
    else
        NOW=$(( $(date +%s%N) / 1000000 ))
    fi
}

# Sets REL to the time since the run started.
rel_now() { now_ms; REL=$(( NOW - T0 )); }

ms_to_sec() {            # 1234 -> 1.234
    printf "%d.%03d" $(( $1 / 1000 )) $(( $1 % 1000 ))
}

# Prints one line of the event log (colours are added by visual.sh)
log_event() {
    (( VERBOSE )) || return 0
    rel_now
    print_event "$(ms_to_sec $REL)" "$*"
}

# ---------- process state ----------
# Reads the state letter of a process from /proc/<pid>/stat
# (the same place ps reads it). Sets STATE:
#   R running, S sleeping, T stopped, Z zombie, X process is gone
job_state() {
    local line
    if read -r line 2> /dev/null < "/proc/$1/stat"; then
        line=${line##*) }
        STATE=${line%% *}
    else
        STATE=X
    fi
}

job_has_exited() {
    job_state "${JOB_PID[$1]}"
    [[ $STATE == Z || $STATE == X ]]
}

# Parent collects the finished child with wait (no zombie is left)
reap_job() {
    local i=$1
    wait "${JOB_PID[$i]}" 2> /dev/null
    JOB_DONE[$i]=1
    (( DONE_COUNT++ ))
    rel_now
    JOB_FINISH[$i]=$REL
    log_event "${JOB_NAME[$i]} finished, collected by parent with wait"
}

# ---------- creating jobs ----------
# Every job is a child of this script. The child first stops itself
# (kill -STOP $BASHPID) and only then runs the program with exec, so
# no job uses the CPU before the scheduler allows it. exec keeps the
# same PID.
launch_jobs() {
    local i tries
    JOB_PID=(); JOB_FIRST=(); JOB_FINISH=(); JOB_DONE=(); JOB_READY_AT=(); JOB_RAN=(); JOB_LAST=()
    DONE_COUNT=0
    : > "$PID_FILE"
    for (( i = 0; i < NJOBS; i++ )); do
        ( kill -STOP $BASHPID
          exec -a "job_${JOB_NAME[$i]}" "$WORKLOAD" "${JOB_TYPE[$i]}" "${JOB_BURST[$i]}" ) &
        JOB_PID[$i]=$!
        JOB_DONE[$i]=0
        JOB_READY_AT[$i]=0
        JOB_RAN[$i]=0
        JOB_LAST[$i]=${JOB_ARRIVAL[$i]}
        echo "${JOB_NAME[$i]} ${JOB_PID[$i]}" >> "$PID_FILE"
    done
    # make sure every child has reached the stopped state (T)
    for (( i = 0; i < NJOBS; i++ )); do
        tries=0
        job_state "${JOB_PID[$i]}"
        while [[ $STATE != T ]] && (( tries < 100 )); do
            sleep 0.01; (( tries++ )); job_state "${JOB_PID[$i]}"
        done
    done
    (( VERBOSE )) && echo "  $NJOBS processes created and paused (state T)."
    now_ms; T0=$NOW; REL=0
}

# ---------- giving the CPU to a job ----------
# run_slice <job> <max_ms> <detect_io>
#   max_ms    0 = run until the job finishes (non-preemptive)
#   detect_io 1 = if the job goes to sleep (waiting for I/O), take the
#                 CPU back and give it to another job
# Returns: 0 job finished, 1 time slice used up, 2 job blocked on I/O
run_slice() {
    local i=$1 max=$2 detect=$3 pid=${JOB_PID[$1]} start sleeping=0 result
    rel_now
    start=$REL
    [[ -z ${JOB_FIRST[$i]:-} ]] && JOB_FIRST[$i]=$start

    kill -CONT "$pid" 2> /dev/null
    log_event "${JOB_NAME[$i]} RUNNING  (SIGCONT sent to PID $pid)"

    while true; do
        sleep $POLL
        job_state "$pid"
        rel_now
        if [[ $STATE == Z || $STATE == X ]]; then
            result=0; break
        fi
        if (( detect )) && [[ $STATE == S ]]; then
            (( sleeping++ ))
            if (( sleeping >= 3 )); then result=2; break; fi
        else
            sleeping=0
        fi
        if (( max > 0 && REL - start >= max )); then
            result=1; break
        fi
    done

    if (( result != 0 )); then
        kill -STOP "$pid" 2> /dev/null
        # the job may have finished at the same moment
        job_has_exited "$i" && result=0
    fi

    gantt_add "${JOB_NAME[$i]}" "$start" "$REL"
    JOB_RAN[$i]=$(( JOB_RAN[i] + REL - start ))
    JOB_LAST[$i]=$REL

    case $result in
        0) reap_job "$i" ;;
        1) log_event "${JOB_NAME[$i]} STOPPED  (time slice over, SIGSTOP)" ;;
        2) JOB_READY_AT[$i]=$(( REL + BLOCK_WAIT_MS ))
           log_event "${JOB_NAME[$i]} BLOCKED  (sleeping for I/O, CPU given to others)" ;;
    esac
    return $result
}

# CPU has nothing to run until <target_ms>
idle_until() {
    local target=$1
    rel_now
    (( target <= REL )) && return
    log_event "CPU idle until $(ms_to_sec "$target")s"
    sleep "$(ms_to_sec $(( target - REL )))"
    gantt_add "IDLE" "$REL" "$target"
}

# ---------- helpers used by the algorithms ----------
job_ready() {          # arrived, not finished, not waiting for I/O
    local i=$1
    (( ! JOB_DONE[i] && JOB_ARRIVAL[i] <= REL && JOB_READY_AT[i] <= REL ))
}

# Earliest future event: next arrival or a job coming back from I/O.
# Sets NEXT_EVENT (-1 if none).
next_event_time() {
    local i t
    NEXT_EVENT=-1
    for (( i = 0; i < NJOBS; i++ )); do
        (( JOB_DONE[i] )) && continue
        t=${JOB_ARRIVAL[$i]}
        (( t <= REL )) && t=${JOB_READY_AT[$i]}
        if (( t > REL )) && (( NEXT_EVENT < 0 || t < NEXT_EVENT )); then
            NEXT_EVENT=$t
        fi
    done
}

# Next arrival only (used for preemption). Sets NEXT_ARRIVAL (-1 if none).
next_arrival_time() {
    local i
    NEXT_ARRIVAL=-1
    for (( i = 0; i < NJOBS; i++ )); do
        if (( !JOB_DONE[i] && JOB_ARRIVAL[i] > REL )); then
            if (( NEXT_ARRIVAL < 0 || JOB_ARRIVAL[i] < NEXT_ARRIVAL )); then
                NEXT_ARRIVAL=${JOB_ARRIVAL[$i]}
            fi
        fi
    done
}

# ---------- safe exit ----------
# Resumes, terminates and collects every job that is still alive,
# so no orphan or zombie process stays behind.
cleanup_jobs() {
    local i pid
    for (( i = 0; i < ${#JOB_PID[@]}; i++ )); do
        pid=${JOB_PID[$i]:-}
        [[ -z $pid ]] && continue
        if kill -0 "$pid" 2> /dev/null; then
            kill -TERM "$pid" 2> /dev/null
            kill -CONT "$pid" 2> /dev/null
            wait "$pid" 2> /dev/null
        fi
    done
    JOB_PID=()
    [[ -n ${PID_FILE:-} ]] && : > "$PID_FILE"
}
