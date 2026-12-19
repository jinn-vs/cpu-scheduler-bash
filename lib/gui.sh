#!/bin/bash
# ============================================================
#  gui.sh - Graphical user interface in the terminal (whiptail)
#  Author : Muhammad Ali Qamer
#
#  whiptail draws dialog boxes, menus, forms and progress bars
#  inside the terminal. It writes the user's choice to stderr, so
#  every call uses  3>&1 1>&2 2>&3  to swap stdout and stderr and
#  catch the choice in a variable. The exit status is 0 for OK
#  and 1 for Cancel/Esc.
# ============================================================

TITLE="CPU Scheduler for Real Linux Processes"
GUI_TMP="/tmp/cpu_scheduler_${USER:-user}_gui.txt"

# Colour theme for the dialog boxes
export NEWT_COLORS='
root=white,blue
window=black,lightgray
border=black,lightgray
title=blue,lightgray
button=white,blue
actbutton=white,red
compactbutton=black,lightgray
listbox=black,lightgray
actlistbox=white,blue
actsellistbox=white,blue
entry=black,white
textbox=black,lightgray
roottext=white,blue
emptyscale=,gray
fullscale=,blue
'

# Dialog size that fits the terminal
gui_size() {
    local rows cols
    rows=$(tput lines 2> /dev/null || echo 24)
    cols=$(tput cols 2> /dev/null || echo 80)
    H=$(( rows - 4 )); (( H > 30 )) && H=30; (( H < 18 )) && H=18
    W=$(( cols - 6 )); (( W > 100 )) && W=100; (( W < 70 )) && W=70
}

msg()     { gui_size; whiptail --backtitle "$TITLE" --title "$1" --msgbox "$2" 14 $(( W < 76 ? W : 76 )); }
yesno()   { whiptail --backtitle "$TITLE" --title "$1" --yesno "$2" 10 70; }
# Shows a text file in a box. Short text: Enter closes it.
# Long text gets a scroll bar (arrows/PgUp/PgDn), then Tab + Enter closes it.
textbox() {
    local lines
    gui_size
    lines=$(( $(wc -l < "$2") + 7 ))
    if (( lines <= H )); then
        whiptail --backtitle "$TITLE" --title "$1" --msgbox "$(cat "$2")" "$lines" "$W"
    else
        whiptail --backtitle "$TITLE" --title "$1  (scroll with arrows, Tab then Enter to close)" \
                 --scrolltext --msgbox "$(cat "$2")" "$H" "$W"
    fi
}

# input <title> <question> <default>   -> answer in ANSWER, returns 1 on Cancel
input() {
    ANSWER=$(whiptail --backtitle "$TITLE" --title "$1" --inputbox "$2" 10 70 "$3" 3>&1 1>&2 2>&3) || return 1
}

# Asks for a number in a range until it is valid
input_number() {
    local title=$1 question=$2 default=$3 min=$4 max=$5
    while true; do
        input "$title" "$question" "$default" || return 1
        if [[ $ANSWER =~ ^[0-9]+$ ]] && (( ANSWER >= min && ANSWER <= max )); then
            return 0
        fi
        msg "Invalid input" "Please enter a whole number from $min to $max."
    done
}

# Runs a command and shows everything it printed in a scrollable box
show_output() {
    local title=$1; shift
    COLOR=0 "$@" > "$GUI_TMP" 2>&1
    textbox "$title" "$GUI_TMP"
}

# ---------- job entry ----------
gui_enter_jobs() {
    local count i name type arrival burst prio err
    input_number "Enter jobs" "How many jobs do you want to enter? (1-10)" 3 1 10 || return
    count=$ANSWER
    clear_jobs
    for (( i = 1; i <= count; i++ )); do
        while true; do
            input "Job $i of $count" "Job name (letters/digits, up to 8):" "P$i" || return
            name=$ANSWER
            type=$(whiptail --backtitle "$TITLE" --title "Job $i of $count: $name" \
                   --radiolist "Choose the job type (space to select, Enter to confirm):" 13 70 3 \
                   cpu   "CPU-bound   (uses the CPU non-stop)"        ON \
                   io    "I/O-bound   (100 ms CPU, 300 ms waiting)"   OFF \
                   mixed "Mixed       (300 ms CPU, 100 ms waiting)"   OFF \
                   3>&1 1>&2 2>&3) || return
            input "Job $i of $count: $name" "Arrival time in ms (0-60000):" "$(( (i - 1) * 300 ))" || return
            arrival=$ANSWER
            input "Job $i of $count: $name" "Burst time = CPU time needed, in ms (100-20000):" "1000" || return
            burst=$ANSWER
            input "Job $i of $count: $name" "Priority from 1 to 10 (1 = highest):" "5" || return
            prio=$ANSWER
            if err=$(validate_job "$name" "$type" "$arrival" "$burst" "$prio"); then
                add_job "$name" "$type" "$arrival" "$burst" "$prio"
                break
            fi
            msg "Invalid job" "$err.\n\nPlease enter job $i again."
        done
    done
    show_output "Jobs entered" show_jobs
}

gui_load_file() {
    local items=() f desc choice
    for f in "$DIR"/jobs/*.txt; do
        [[ -f $f ]] || continue
        desc=$(head -n 1 "$f" | cut -c3- | cut -c1-55)
        items+=("$(basename "$f")" "$desc")
    done
    if (( ${#items[@]} == 0 )); then msg "No files" "No job files found in the jobs/ folder."; return; fi
    gui_size
    choice=$(whiptail --backtitle "$TITLE" --title "Load jobs from a file" \
             --menu "Choose a job file from the jobs/ folder:" 16 "$W" 6 "${items[@]}" 3>&1 1>&2 2>&3) || return
    { load_jobs_file "$DIR/jobs/$choice"; show_jobs; } > "$GUI_TMP" 2>&1
    textbox "Loaded: $choice" "$GUI_TMP"
}

gui_random_jobs() {
    input_number "Random jobs" "How many random jobs? (2-10)" 5 2 10 || return
    generate_random_jobs "$ANSWER" > /dev/null
    show_output "Random jobs" show_jobs
}

gui_need_jobs() {
    (( NJOBS > 0 )) && return 0
    msg "No jobs" "Please enter, load or generate jobs first."
    return 1
}

# ---------- running ----------
gui_run_algorithm() {
    local alg key
    gui_size
    alg=$(whiptail --backtitle "$TITLE" --title "Run a scheduling algorithm" \
          --radiolist "Choose an algorithm (space to select, Enter to run):" 16 "$W" 6 \
          FCFS     "First Come First Served         (non-preemptive)"  ON \
          SJF      "Shortest Job First              (non-preemptive)"  OFF \
          SRTF     "Shortest Remaining Time First   (preemptive)"      OFF \
          PRIORITY "Priority  (aging: $( (( AGING )) && echo ON || echo OFF ))                (preemptive)" OFF \
          RR       "Round Robin, quantum $QUANTUM ms     (preemptive)" OFF \
          MLFQ     "Multilevel Feedback Queue       (preemptive)"      OFF \
          3>&1 1>&2 2>&3) || return
    clear
    echo "${C_BOLD}Running $(algorithm_title "$alg") on $NJOBS real processes${C_RESET}"
    echo "Tip: open a second terminal and run  ./scheduler.sh --monitor  to watch the states."
    run_one "$alg"
    echo
    read -r -s -n 1 -p " Press  o  to open the visual report in the browser, any other key for the menu ... " key
    [[ $key == o ]] && { open_in_browser "$LAST_HTML" || msg "Browser" "Could not open a browser. The file is:\n$LAST_HTML"; }
}

gui_compare() {
    ( trap cleanup_jobs EXIT
      comparison_mode gauge ) |
        whiptail --backtitle "$TITLE" --title "Comparing all algorithms" \
                 --gauge "Starting ..." 8 70 0
    textbox "Comparison of all algorithms" "$LAST_COMPARE_FILE"
    if yesno "Visual report" "Open the comparison bar chart in the browser?"; then
        open_in_browser "$(cat "$LAST_COMPARE_FILE.html")" || msg "Browser" "Could not open a browser."
    fi
}

gui_linux() {
    clear
    echo "${C_BOLD}Our Priority scheduler vs the Linux scheduler (nice)${C_RESET}"
    compare_with_linux
    echo
    read -r -s -n 1 -p " Press any key to return to the menu ... " _
}

# ---------- settings, reports, about ----------
gui_settings() {
    local choice
    while true; do
        gui_size
        choice=$(whiptail --backtitle "$TITLE" --title "Settings" --menu "Choose a setting to change:" 17 "$W" 6 \
            1 "Time quantum for Round Robin / MLFQ   [$QUANTUM ms]" \
            2 "Event log during runs                 [$( (( VERBOSE )) && echo ON || echo OFF )]" \
            3 "Aging for Priority scheduling         [$( (( AGING )) && echo ON || echo OFF )]" \
            4 "Aging step                            [$AGING_MS ms]" \
            5 "MLFQ priority boost interval          [$BOOST_MS ms]" \
            6 "Back" 3>&1 1>&2 2>&3) || return
        case $choice in
            1) input_number "Time quantum" "Time quantum in ms (100-5000):" "$QUANTUM" 100 5000 && QUANTUM=$ANSWER ;;
            2) VERBOSE=$(( !VERBOSE )) ;;
            3) AGING=$(( !AGING )) ;;
            4) input_number "Aging step" "Raise priority by 1 for every ... ms of waiting (200-10000):" "$AGING_MS" 200 10000 && AGING_MS=$ANSWER ;;
            5) input_number "MLFQ boost" "Move all jobs back to level 0 every ... ms (1000-30000):" "$BOOST_MS" 1000 30000 && BOOST_MS=$ANSWER ;;
            6) return ;;
        esac
    done
}

gui_reports() {
    local items=() f choice
    while read -r f; do
        items+=("$f" "")
    done < <(ls -1t "$REPORT_DIR" 2> /dev/null | grep -E '^(report|visual)_' | head -n 25)
    if (( ${#items[@]} == 0 )); then msg "Reports" "No reports saved yet."; return; fi
    gui_size
    choice=$(whiptail --backtitle "$TITLE" --title "Saved reports (newest first)" \
             --menu "Text reports open here, visual_*.html reports open in the browser:" "$H" "$W" $(( H - 8 )) \
             "${items[@]}" 3>&1 1>&2 2>&3) || return
    if [[ $choice == *.html ]]; then
        open_in_browser "$REPORT_DIR/$choice" || msg "Browser" "Could not open a browser."
    else
        textbox "$choice" "$REPORT_DIR/$choice"
    fi
}

gui_about() {
    msg "About this project" "CPU Scheduler for Real Linux Processes using Shell Scripting
Built in Bash for the CSC322 Operating Systems Lab

Author: Muhammad Ali Qamer

Started as a group project for the CSC322 Operating Systems Lab
(with Javeria Zulfikar and Saim Sohail)."
}

gui_main() {
    local choice
    while true; do
        gui_size
        choice=$(whiptail --backtitle "$TITLE   |   by Muhammad Ali Qamer" \
            --title "Main Menu" --cancel-button "Exit" \
            --menu "Jobs loaded: $NJOBS     Quantum: $QUANTUM ms     Aging: $( (( AGING )) && echo ON || echo OFF )" \
            "$H" "$W" $(( H - 8 )) \
            1  "Enter jobs" \
            2  "Load jobs from a file" \
            3  "Generate random jobs" \
            4  "Show current jobs" \
            5  "Run a scheduling algorithm" \
            6  "Compare all algorithms (with progress bar + chart)" \
            7  "Compare Priority with the Linux scheduler (nice)" \
            8  "Settings" \
            9  "Saved reports" \
            10 "Live monitor (how to open)" \
            11 "About the project" \
            3>&1 1>&2 2>&3)
        if (( $? != 0 )); then
            yesno "Exit" "Do you want to exit the scheduler?" && { clear; exit 0; }
            continue
        fi
        case $choice in
            1) gui_enter_jobs ;;
            2) gui_load_file ;;
            3) gui_random_jobs ;;
            4) show_output "Current jobs" show_jobs ;;
            5) gui_need_jobs && gui_run_algorithm ;;
            6) gui_need_jobs && gui_compare ;;
            7) gui_need_jobs && gui_linux ;;
            8) gui_settings ;;
            9) gui_reports ;;
            10) msg "Live monitor" "Open a SECOND Ubuntu terminal in the project folder and run:\n\n    ./scheduler.sh --monitor\n\nThen run any algorithm here. The monitor shows every job's state live:\nR = running, T = stopped by the scheduler, S = waiting for I/O." ;;
            11) gui_about ;;
        esac
    done
}
