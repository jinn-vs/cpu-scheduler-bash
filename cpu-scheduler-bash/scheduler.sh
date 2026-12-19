#!/bin/bash
# ============================================================
#  CPU Scheduler for Real Linux Processes using Shell Scripting
#
#  Author: Muhammad Ali Qamer
#
#  Usage:
#    ./scheduler.sh                      graphical menu (GUI)
#    ./scheduler.sh --text               simple text menu
#    ./scheduler.sh --monitor            live process monitor (2nd terminal)
#    ./scheduler.sh --run ALG FILE       run one algorithm on a job file
#                                        ALG = FCFS SJF SRTF PRIORITY RR MLFQ ALL LINUX
# ============================================================

DIR="$(cd "$(dirname "$0")" && pwd)"
WORKLOAD="$DIR/workload/workload"
REPORT_DIR="$DIR/reports"
PID_FILE="/tmp/cpu_scheduler_${USER:-user}.pids"
VERBOSE=1

source "$DIR/lib/jobs.sh"
source "$DIR/lib/process_control.sh"
source "$DIR/lib/metrics.sh"
source "$DIR/lib/algorithms.sh"
source "$DIR/lib/analysis.sh"
source "$DIR/lib/visual.sh"
source "$DIR/lib/gui.sh"

# Safe exit: whatever happens (Ctrl+C, error, normal exit) every
# job is terminated and collected, so no orphan/zombie is left.
on_exit() { cleanup_jobs; }
on_interrupt() { echo; echo " Interrupted - cleaning up all jobs ..."; exit 130; }
trap on_exit EXIT
trap on_interrupt INT TERM

check_workload() {
    if [[ ! -x $WORKLOAD ]]; then
        echo "The workload program is not compiled yet. Run:  ./setup.sh"
        exit 1
    fi
}

banner() {
    clear
    echo "=============================================================="
    echo "     CPU SCHEDULER FOR REAL LINUX PROCESSES (Bash)"
    echo "     by Muhammad Ali Qamer"
    echo "=============================================================="
    echo "  Jobs loaded: $NJOBS    Time quantum: $QUANTUM ms    Event log: $( (( VERBOSE )) && echo ON || echo OFF )"
    echo "--------------------------------------------------------------"
}

pause() { read -r -p " Press Enter to continue ..." _; }

need_jobs() {
    if (( NJOBS == 0 )); then
        echo " Please enter or load jobs first (options 1-3)."
        return 1
    fi
}

run_one() {
    local alg=$1
    run_algorithm "$alg"
    compute_results
    print_gantt
    print_results "$(algorithm_title "$alg")"
    save_report "$(algorithm_title "$alg")"
    export_run_html "$(algorithm_title "$alg")"
    echo " Visual report: $LAST_HTML"
}

algorithm_menu() {
    local PS3=" Choose algorithm: "
    select choice in "FCFS" "SJF (non-preemptive)" "SRTF (preemptive SJF)" "Priority (preemptive)" \
                     "Round Robin" "MLFQ (3 levels)" "Back"; do
        case $REPLY in
            1) run_one FCFS; break ;;
            2) run_one SJF; break ;;
            3) run_one SRTF; break ;;
            4) run_one PRIORITY; break ;;
            5) run_one RR; break ;;
            6) run_one MLFQ; break ;;
            7) break ;;
            *) echo " Invalid choice." ;;
        esac
    done
}

settings_menu() {
    local PS3=" Setting to change: "
    select choice in "Time quantum (now $QUANTUM ms)" \
                     "Event log on/off (now $( (( VERBOSE )) && echo ON || echo OFF ))" \
                     "MLFQ boost interval (now $BOOST_MS ms)" \
                     "Aging for Priority on/off (now $( (( AGING )) && echo ON || echo OFF ))" "Back"; do
        case $REPLY in
            1) ask " New quantum in ms (100-5000): " '^[0-9]+$'
               if (( ANSWER >= 100 && ANSWER <= 5000 )); then QUANTUM=$ANSWER; else echo " Out of range."; fi
               break ;;
            2) VERBOSE=$(( !VERBOSE )); break ;;
            3) ask " New boost interval in ms (1000-30000): " '^[0-9]+$'
               if (( ANSWER >= 1000 && ANSWER <= 30000 )); then BOOST_MS=$ANSWER; else echo " Out of range."; fi
               break ;;
            4) AGING=$(( !AGING )); break ;;
            5) break ;;
            *) echo " Invalid choice." ;;
        esac
    done
}

main_menu() {
    local file
    while true; do
        banner
        local PS3=" Enter your choice: "
        select choice in "Enter jobs manually" "Load jobs from a file" "Generate random jobs" \
                         "Show current jobs" "Run a scheduling algorithm" "Compare all algorithms" \
                         "Compare Priority with the Linux scheduler (nice)" "Settings" \
                         "View saved reports" "How to open the live monitor" "Exit"; do
            case $REPLY in
                1) enter_jobs_manually ;;
                2) echo " Job files:"; ls -1 "$DIR/jobs"
                   read -r -p " File name (from jobs/ folder or full path): " file
                   [[ -f $DIR/jobs/$file ]] && file="$DIR/jobs/$file"
                   load_jobs_file "$file" && show_jobs ;;
                3) ask " How many jobs (2-10)? " '^([2-9]|10)$'
                   generate_random_jobs "$ANSWER"; show_jobs ;;
                4) show_jobs ;;
                5) need_jobs && algorithm_menu ;;
                6) need_jobs && comparison_mode ;;
                7) need_jobs && compare_with_linux ;;
                8) settings_menu ;;
                9) view_reports ;;
                10) echo " Open a second Ubuntu terminal in this folder and run:"
                    echo "     ./scheduler.sh --monitor"
                    echo " Then run any algorithm here and watch the job states change." ;;
                11) echo " Goodbye."; exit 0 ;;
                *) echo " Invalid choice."; continue ;;
            esac
            pause
            break
        done
    done
}

# ---------- start ----------
case ${1:-} in
    --monitor)
        live_monitor
        ;;
    --run)
        check_workload
        load_jobs_file "${3:-$DIR/jobs/sample_jobs.txt}" > /dev/null || exit 1
        case ${2:-} in
            ALL)   comparison_mode ;;
            LINUX) compare_with_linux ;;
            FCFS|SJF|SRTF|PRIORITY|RR|MLFQ) show_jobs; run_one "$2" ;;
            *) echo "ALG must be FCFS, SJF, SRTF, PRIORITY, RR, MLFQ, ALL or LINUX"; exit 1 ;;
        esac
        ;;
    --text)
        check_workload
        main_menu
        ;;
    "")
        check_workload
        if command -v whiptail > /dev/null && [[ -t 0 && -t 1 ]]; then
            gui_main
        else
            echo "whiptail not found (install it with: sudo apt install whiptail). Using the text menu."
            sleep 2
            main_menu
        fi
        ;;
    *)
        echo "Usage: $0 [--text | --monitor | --run ALG FILE]"
        ;;
esac
