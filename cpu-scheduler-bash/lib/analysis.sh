#!/bin/bash
# ============================================================
#  analysis.sh - Gantt chart, context switches, comparison mode
#  Author : Muhammad Ali Qamer
#
#  The Gantt chart is stored in three parallel arrays:
#    G_LABEL[k]  job name (or IDLE)
#    G_START[k]  start time (ms)
#    G_END[k]    end time (ms)
# ============================================================

G_LABEL=(); G_START=(); G_END=()
CONTEXT_SWITCHES=0
LAST_JOB=""

gantt_reset() {
    G_LABEL=(); G_START=(); G_END=()
    CONTEXT_SWITCHES=0
    LAST_JOB=""
}

# Adds one piece of CPU time to the chart. If the same job ran again
# right after itself, the two pieces are joined into one.
# A context switch is counted whenever the CPU moves to a different job.
gantt_add() {
    local label=$1 start=$2 end=$3 n=${#G_LABEL[@]}
    (( end <= start )) && return

    if [[ $label != IDLE ]]; then
        if [[ -n $LAST_JOB && $LAST_JOB != "$label" ]]; then
            (( CONTEXT_SWITCHES++ ))
        fi
        LAST_JOB=$label
    fi

    if (( n > 0 )) && [[ ${G_LABEL[n-1]} == "$label" ]] && (( start - G_END[n-1] <= 30 )); then
        G_END[n-1]=$end
    else
        G_LABEL[n]=$label
        G_START[n]=$start
        G_END[n]=$end
    fi
}

# (print_gantt, the coloured chart, is in visual.sh)

# Runs the same jobs under all six algorithms and ranks them.
# comparison_mode         normal: progress and table on screen
# comparison_mode gauge   GUI: prints only progress for the progress bar;
#                         the table is written to $LAST_COMPARE_FILE
LAST_COMPARE_FILE="/tmp/cpu_scheduler_${USER:-user}_compare.txt"

comparison_mode() {
    local mode=${1:-} alg saved=$VERBOSE i k=0 rows=() file sorted
    local algs=(FCFS SJF SRTF PRIORITY RR MLFQ)
    VERBOSE=0
    for alg in "${algs[@]}"; do
        if [[ $mode == gauge ]]; then
            printf 'XXX\n%d\nRunning %s ...\nXXX\n' $(( k * 100 / ${#algs[@]} )) "$(algorithm_title "$alg")"
        else
            printf " Running %-30s ... " "$(algorithm_title "$alg")"
        fi
        run_algorithm "$alg"
        compute_results
        rows+=("$AVG_WT|$AVG_TAT|$AVG_RT|$CONTEXT_SWITCHES|$UTIL|$(algorithm_title "$alg")")
        [[ $mode == gauge ]] || echo "done (avg waiting $AVG_WT ms)"
        (( k++ ))
    done
    VERBOSE=$saved
    [[ $mode == gauge ]] && printf 'XXX\n100\nDone\nXXX\n'

    sorted=$(printf '%s\n' "${rows[@]}" | sort -t'|' -k1,1n)
    mkdir -p "$REPORT_DIR"
    file="$REPORT_DIR/report_$(date +%Y-%m-%d_%H-%M-%S)_COMPARISON.txt"
    {
        echo
        echo " Comparison of all algorithms on the same jobs (ranked by average waiting time)"
        echo " Time quantum for Round Robin / MLFQ: $QUANTUM ms"
        printf " %-4s %-30s %9s %9s %9s %9s %6s\n" "Rank" "Algorithm" "Avg wait" "Avg TAT" "Avg resp" "Switches" "CPU%"
        printf " %s\n" "-------------------------------------------------------------------------------"
        i=1
        while IFS='|' read -r wt tat rt cs util name; do
            printf " %-4s %-30s %6d ms %6d ms %6d ms %9d %5d%%\n" "$i" "$name" "$wt" "$tat" "$rt" "$cs" "$util"
            (( i++ ))
        done <<< "$sorted"
        printf " %s\n" "-------------------------------------------------------------------------------"
        echo " Best algorithm for these jobs: $(head -n 1 <<< "$sorted" | cut -d'|' -f6)"
    } > "$file"
    cp "$file" "$LAST_COMPARE_FILE"
    export_compare_html <<< "$sorted"
    echo "$LAST_HTML" > "$LAST_COMPARE_FILE.html"
    echo " Visual report: $LAST_HTML" >> "$LAST_COMPARE_FILE"
    if [[ $mode != gauge ]]; then
        cat "$file"
        echo " Comparison saved: $file"
        echo " Visual report  : $LAST_HTML"
    fi
}
