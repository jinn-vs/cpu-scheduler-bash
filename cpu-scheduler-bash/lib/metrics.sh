#!/bin/bash
# ============================================================
#  metrics.sh - Results, live monitor, reports, Linux comparison
#  Author : Muhammad Ali Qamer
#
#  For every job (times in ms, measured with the system clock):
#    Turnaround time = finish time - arrival time
#    Waiting time    = turnaround time - burst time
#    Response time   = first time on CPU - arrival time
# ============================================================

RES_TAT=(); RES_WT=(); RES_RT=()
AVG_TAT=0; AVG_WT=0; AVG_RT=0
MAKESPAN=0; BUSY=0; UTIL=0; THROUGHPUT=""

compute_results() {
    local i sum_tat=0 sum_wt=0 sum_rt=0 last=0 k
    RES_TAT=(); RES_WT=(); RES_RT=()
    for (( i = 0; i < NJOBS; i++ )); do
        RES_TAT[$i]=$(( JOB_FINISH[i] - JOB_ARRIVAL[i] ))
        RES_WT[$i]=$(( RES_TAT[i] - JOB_BURST[i] ))
        (( RES_WT[i] < 0 )) && RES_WT[$i]=0
        RES_RT[$i]=$(( JOB_FIRST[i] - JOB_ARRIVAL[i] ))
        (( RES_RT[i] < 0 )) && RES_RT[$i]=0
        (( sum_tat += RES_TAT[i], sum_wt += RES_WT[i], sum_rt += RES_RT[i] ))
        (( JOB_FINISH[i] > last )) && last=${JOB_FINISH[$i]}
    done
    AVG_TAT=$(( sum_tat / NJOBS ))
    AVG_WT=$(( sum_wt / NJOBS ))
    AVG_RT=$(( sum_rt / NJOBS ))
    MAKESPAN=$last

    # CPU busy time = all Gantt segments except IDLE
    BUSY=0
    for (( k = 0; k < ${#G_LABEL[@]}; k++ )); do
        [[ ${G_LABEL[$k]} != IDLE ]] && (( BUSY += G_END[k] - G_START[k] ))
    done
    (( MAKESPAN > 0 )) && UTIL=$(( BUSY * 100 / MAKESPAN )) || UTIL=0

    # throughput in jobs per second, 2 decimal places
    local tp=0
    (( MAKESPAN > 0 )) && tp=$(( NJOBS * 100000 / MAKESPAN ))
    THROUGHPUT=$(printf "%d.%02d" $(( tp / 100 )) $(( tp % 100 )))
}

print_results() {
    local alg=$1 i
    echo
    echo " Results - $alg"
    printf " %-8s %-6s %8s %8s %8s %8s %10s %9s %9s\n" \
           "Job" "Type" "Arrival" "Burst" "Prio" "Finish" "Turnaround" "Waiting" "Response"
    printf " %s\n" "-----------------------------------------------------------------------------------"
    for (( i = 0; i < NJOBS; i++ )); do
        printf " %-8s %-6s %8d %8d %8d %8d %10d %9d %9d\n" \
            "${JOB_NAME[$i]}" "${JOB_TYPE[$i]}" "${JOB_ARRIVAL[$i]}" "${JOB_BURST[$i]}" \
            "${JOB_PRIO[$i]}" "${JOB_FINISH[$i]}" "${RES_TAT[$i]}" "${RES_WT[$i]}" "${RES_RT[$i]}"
    done
    printf " %s\n" "-----------------------------------------------------------------------------------"
    echo " (all times in milliseconds)"
    echo
    printf " Average turnaround time : %6d ms\n" "$AVG_TAT"
    printf " Average waiting time    : %6d ms\n" "$AVG_WT"
    printf " Average response time   : %6d ms\n" "$AVG_RT"
    printf " Total time (makespan)   : %6d ms\n" "$MAKESPAN"
    printf " CPU utilization         : %6d %%\n" "$UTIL"
    printf " Throughput              : %6s jobs/second\n" "$THROUGHPUT"
    printf " Context switches        : %6d\n" "$CONTEXT_SWITCHES"
}

# ---------- reports ----------
# Saves a report and shows it on screen at the same time (tee).
# The SUMMARY line is used later to search and sort old reports.
save_report() {
    local alg=$1 file
    mkdir -p "$REPORT_DIR"
    file="$REPORT_DIR/report_$(date +%Y-%m-%d_%H-%M-%S)_${alg// /_}.txt"
    {
        COLOR=0                     # no colour codes inside the text file
        echo "CPU Scheduler Report"
        echo "Algorithm : $alg"
        echo "Date      : $(date)"
        [[ $alg == *"Round Robin"* || $alg == MLFQ* ]] && echo "Quantum   : $QUANTUM ms"
        [[ $alg == *aging* ]] && echo "Aging     : +1 priority every $AGING_MS ms of waiting"
        show_jobs
        print_gantt
        print_results "$alg"
        echo
        echo "SUMMARY|$alg|$AVG_WT|$AVG_TAT|$AVG_RT|$CONTEXT_SWITCHES|$(date +%Y-%m-%d_%H:%M:%S)"
    } | tee "$file" > /dev/null
    chmod 644 "$file"
    echo " Report saved: $file"
}

view_reports() {
    local choice word
    if ! ls "$REPORT_DIR"/report_*.txt > /dev/null 2>&1; then
        echo "No reports saved yet."; return
    fi
    echo
    echo " 1) List latest reports"
    echo " 2) Search reports by algorithm name"
    echo " 3) Best runs (lowest average waiting time)"
    echo " 4) Open a report"
    read -r -p " Choice: " choice
    case $choice in
        1) ls -1t "$REPORT_DIR" | grep '^report_' | head -n 15
           echo " Total reports: $(ls "$REPORT_DIR" | grep -c '^report_')" ;;
        2) read -r -p " Algorithm (e.g. FCFS, SJF, Priority, Round, MLFQ): " word
           grep -h '^SUMMARY' "$REPORT_DIR"/report_*.txt | grep -i -- "$word" |
               while IFS='|' read -r _ alg wt tat rt cs when; do
                   printf " %-22s avg wait %6s ms  avg TAT %6s ms  %s\n" "$alg" "$wt" "$tat" "$when"
               done ;;
        3) echo " Algorithm              Avg wait   Avg TAT    Date"
           grep -h '^SUMMARY' "$REPORT_DIR"/report_*.txt | sort -t'|' -k3,3n | head -n 10 |
               while IFS='|' read -r _ alg wt tat rt cs when; do
                   printf " %-22s %6s ms  %6s ms  %s\n" "$alg" "$wt" "$tat" "$when"
               done ;;
        4) ls -1t "$REPORT_DIR" | grep '^report_' | head -n 15
           read -r -p " File name: " word
           [[ -f $REPORT_DIR/$word ]] && less "$REPORT_DIR/$word" || echo " Not found." ;;
        *) echo " Invalid choice." ;;
    esac
}

# ---------- live monitor (run in a second terminal) ----------
# Shows every job's PID, state, nice value and CPU usage, refreshed
# every second, while the scheduler runs in the first terminal.
live_monitor() {
    local key name pid info stat ni cpu time meaning found
    while true; do
        clear
        echo "================ LIVE PROCESS MONITOR ================   $(date +%H:%M:%S)"
        printf " %-8s %7s %5s %4s %6s %9s   %s\n" "Job" "PID" "STAT" "NI" "%CPU" "CPU TIME" "Meaning"
        echo " ---------------------------------------------------------------------"
        found=0
        if [[ -f $PID_FILE ]]; then
            while read -r name pid; do
                info=$(ps -o stat=,ni=,pcpu=,cputime= -p "$pid" 2> /dev/null) || continue
                read -r stat ni cpu time <<< "$info"
                case $stat in
                    R*) meaning="RUNNING on the CPU" ;;
                    S*) meaning="SLEEPING (waiting for I/O)" ;;
                    T*) meaning="STOPPED (ready, waiting for its turn)" ;;
                    Z*) meaning="ZOMBIE (finished, parent has not called wait)" ;;
                    *)  meaning="" ;;
                esac
                printf " %-8s %7s %5s %4s %6s %9s   %s\n" "$name" "$pid" "$stat" "$ni" "$cpu" "$time" "$meaning"
                found=1
            done < "$PID_FILE"
        fi
        (( found )) || echo " No scheduled jobs are running right now. Start a run in the other terminal."
        echo
        echo " Press q to quit."
        read -r -s -n 1 -t 1 key && [[ $key == q ]] && break
    done
}

# ---------- comparison with the Linux scheduler ----------
# Runs the same jobs with NO help from our scheduler. All jobs run
# together and Linux shares the CPU by itself. Each job's priority
# becomes a nice value:  nice = (priority - 1) * 2   (0 .. 18).
# taskset -c 0 puts all jobs on one CPU core, so they really compete
# for the same CPU, as they do in our scheduler.
LNX_FINISH=(); LNX_TAT=()

linux_nice_run() {
    local i pin=() remaining
    command -v taskset > /dev/null && pin=(taskset -c 0)
    JOB_PID=(); JOB_DONE=(); LNX_FINISH=(); LNX_TAT=()
    : > "$PID_FILE"
    now_ms; T0=$NOW
    for (( i = 0; i < NJOBS; i++ )); do
        ( sleep "$(ms_to_sec "${JOB_ARRIVAL[$i]}")"
          exec nice -n $(( (JOB_PRIO[i] - 1) * 2 )) "${pin[@]}" "$WORKLOAD" "${JOB_TYPE[$i]}" "${JOB_BURST[$i]}" ) &
        JOB_PID[$i]=$!
        JOB_DONE[$i]=0
        echo "${JOB_NAME[$i]} ${JOB_PID[$i]}" >> "$PID_FILE"
    done
    remaining=$NJOBS
    while (( remaining > 0 )); do
        sleep $POLL
        for (( i = 0; i < NJOBS; i++ )); do
            (( JOB_DONE[i] )) && continue
            if job_has_exited "$i"; then
                rel_now
                wait "${JOB_PID[$i]}" 2> /dev/null
                JOB_DONE[$i]=1
                LNX_FINISH[$i]=$REL
                LNX_TAT[$i]=$(( REL - JOB_ARRIVAL[i] ))
                (( remaining-- ))
            fi
        done
    done
    JOB_PID=()
    : > "$PID_FILE"
}

compare_with_linux() {
    local i ours=0 lnx=0
    echo
    echo " Step 1/2: running the jobs with OUR Priority scheduler ..."
    local saved=$VERBOSE; VERBOSE=0
    run_algorithm PRIORITY
    VERBOSE=$saved
    compute_results
    local our_tat=("${RES_TAT[@]}")

    echo " Step 2/2: running the same jobs under the LINUX scheduler with nice values ..."
    linux_nice_run

    echo
    echo " Priority scheduling: our scheduler vs Linux scheduler (nice)"
    printf " %-8s %5s %5s %18s %18s\n" "Job" "Prio" "Nice" "Our TAT (ms)" "Linux TAT (ms)"
    printf " %s\n" "-----------------------------------------------------------"
    for (( i = 0; i < NJOBS; i++ )); do
        printf " %-8s %5d %5d %18d %18d\n" "${JOB_NAME[$i]}" "${JOB_PRIO[$i]}" \
               $(( (JOB_PRIO[i] - 1) * 2 )) "${our_tat[$i]}" "${LNX_TAT[$i]}"
        (( ours += our_tat[i], lnx += LNX_TAT[i] ))
    done
    printf " %s\n" "-----------------------------------------------------------"
    printf " %-20s %18d %18d\n" "Average" $(( ours / NJOBS )) $(( lnx / NJOBS ))
    echo
    echo " Our scheduler gives the CPU to ONE job at a time (highest priority first)."
    echo " Linux shares the CPU among all jobs at once; a lower nice value only"
    echo " gives a job a BIGGER SHARE, so low-priority jobs still make progress."
}
