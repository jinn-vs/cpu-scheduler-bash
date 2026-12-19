#!/bin/bash
# ============================================================
#  jobs.sh - Job entry, validation and display
#  Author : Muhammad Ali Qamer
#
#  Every job is stored in parallel arrays, one index per job:
#    JOB_NAME[i]     name, e.g. P1
#    JOB_TYPE[i]     cpu | io | mixed
#    JOB_ARRIVAL[i]  arrival time in ms
#    JOB_BURST[i]    CPU time needed in ms
#    JOB_PRIO[i]     priority 1..10  (1 = highest)
# ============================================================

JOB_NAME=()
JOB_TYPE=()
JOB_ARRIVAL=()
JOB_BURST=()
JOB_PRIO=()
NJOBS=0

clear_jobs() {
    JOB_NAME=(); JOB_TYPE=(); JOB_ARRIVAL=(); JOB_BURST=(); JOB_PRIO=()
    NJOBS=0
}

# Checks one job. Prints the error and returns 1 if it is invalid.
validate_job() {
    local name=$1 type=$2 arrival=$3 burst=$4 prio=$5 i

    if [[ ! $name =~ ^[A-Za-z0-9_]{1,8}$ ]]; then
        echo "Name must be 1-8 letters, digits or _"; return 1
    fi
    for (( i = 0; i < NJOBS; i++ )); do
        if [[ ${JOB_NAME[$i]} == "$name" ]]; then
            echo "Name '$name' is already used"; return 1
        fi
    done
    case $type in
        cpu|io|mixed) ;;
        *) echo "Type must be cpu, io or mixed"; return 1 ;;
    esac
    if [[ ! $arrival =~ ^[0-9]+$ ]] || (( arrival > 60000 )); then
        echo "Arrival time must be a whole number from 0 to 60000 ms"; return 1
    fi
    if [[ ! $burst =~ ^[0-9]+$ ]] || (( burst < 100 || burst > 20000 )); then
        echo "Burst time must be from 100 to 20000 ms"; return 1
    fi
    if [[ ! $prio =~ ^[0-9]+$ ]] || (( prio < 1 || prio > 10 )); then
        echo "Priority must be from 1 to 10"; return 1
    fi
    return 0
}

add_job() {
    JOB_NAME[$NJOBS]=$1
    JOB_TYPE[$NJOBS]=$2
    JOB_ARRIVAL[$NJOBS]=$3
    JOB_BURST[$NJOBS]=$4
    JOB_PRIO[$NJOBS]=$5
    (( NJOBS++ ))
}

# Asks for a value until it passes a regex check
ask() {
    local prompt=$1 pattern=$2 value
    while true; do
        read -r -p "$prompt" value
        if [[ $value =~ $pattern ]]; then
            ANSWER=$value
            return
        fi
        echo "  Invalid input, try again."
    done
}

enter_jobs_manually() {
    local count i name type arrival burst prio err
    ask "How many jobs (1-10)? " '^([1-9]|10)$'
    count=$ANSWER
    clear_jobs
    for (( i = 1; i <= count; i++ )); do
        echo "--- Job $i ---"
        while true; do
            read -r -p "  Name [P$i]: " name
            name=${name:-P$i}
            read -r -p "  Type (cpu/io/mixed) [cpu]: " type
            type=${type:-cpu}
            read -r -p "  Arrival time in ms [0]: " arrival
            arrival=${arrival:-0}
            read -r -p "  Burst (CPU time) in ms [1000]: " burst
            burst=${burst:-1000}
            read -r -p "  Priority 1-10, 1 is highest [5]: " prio
            prio=${prio:-5}
            if err=$(validate_job "$name" "$type" "$arrival" "$burst" "$prio"); then
                add_job "$name" "$type" "$arrival" "$burst" "$prio"
                break
            fi
            echo "  Error: $err. Please enter this job again."
        done
    done
    echo "$NJOBS jobs entered."
}

# File format, one job per line:  name type arrival_ms burst_ms priority
# Lines starting with # are comments.
load_jobs_file() {
    local file=$1 name type arrival burst prio extra err lineno=0 bad=0
    if [[ ! -f $file ]]; then
        echo "File not found: $file"; return 1
    fi
    clear_jobs
    while read -r name type arrival burst prio extra; do
        (( lineno++ ))
        [[ -z $name || $name == \#* ]] && continue
        if (( NJOBS >= 10 )); then
            echo "  Only the first 10 jobs are loaded."; break
        fi
        if err=$(validate_job "$name" "$type" "$arrival" "$burst" "$prio"); then
            add_job "$name" "$type" "$arrival" "$burst" "$prio"
        else
            echo "  Line $lineno skipped: $err"
            (( bad++ ))
        fi
    done < "$file"
    echo "$NJOBS jobs loaded from $file ($bad lines skipped)."
    (( NJOBS > 0 ))
}

generate_random_jobs() {
    local count=$1 i types=(cpu cpu io mixed)
    clear_jobs
    for (( i = 1; i <= count; i++ )); do
        add_job "P$i" \
                "${types[RANDOM % 4]}" \
                $(( (RANDOM % 31) * 100 )) \
                $(( (RANDOM % 26 + 5) * 100 )) \
                $(( RANDOM % 5 + 1 ))
    done
    echo "$count random jobs generated."
}

show_jobs() {
    local i
    if (( NJOBS == 0 )); then
        echo "No jobs entered yet."; return 1
    fi
    printf "\n %-8s %-6s %12s %10s %9s\n" "Job" "Type" "Arrival(ms)" "Burst(ms)" "Priority"
    printf " %s\n" "-------------------------------------------------"
    for (( i = 0; i < NJOBS; i++ )); do
        printf " %-8s %-6s %12d %10d %9d\n" "${JOB_NAME[$i]}" "${JOB_TYPE[$i]}" \
               "${JOB_ARRIVAL[$i]}" "${JOB_BURST[$i]}" "${JOB_PRIO[$i]}"
    done
    echo
}
