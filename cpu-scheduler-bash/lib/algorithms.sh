#!/bin/bash
# ============================================================
#  algorithms.sh - The six CPU scheduling algorithms
#  Author : Muhammad Ali Qamer
#
#  Each algorithm only DECIDES which job runs next and for how
#  long. The actual work (SIGCONT / SIGSTOP / wait) is done by
#  run_slice and idle_until from process_control.sh.
# ============================================================

QUANTUM=500          # Round Robin time quantum (ms)
BOOST_MS=5000        # MLFQ: every 5 s all jobs move back to the top queue
AGING=0              # Priority: 1 = aging on (waiting jobs slowly gain priority)
AGING_MS=500         # Priority: every 0.5 s of waiting raises priority by 1

algorithm_title() {
    case $1 in
        FCFS)     echo "FCFS" ;;
        SJF)      echo "SJF (non-preemptive)" ;;
        PRIORITY) (( AGING )) && echo "Priority (preemptive + aging)" || echo "Priority (preemptive)" ;;
        SRTF)     echo "SRTF (preemptive SJF)" ;;
        RR)       echo "Round Robin" ;;
        MLFQ)     echo "MLFQ (3 levels)" ;;
    esac
}

# Fills ORDER with job numbers sorted by arrival time (ties: input order)
sort_by_arrival() {
    local i
    ORDER=()
    while read -r _ i; do
        ORDER+=("$i")
    done < <(for (( i = 0; i < NJOBS; i++ )); do echo "${JOB_ARRIVAL[$i]} $i"; done | sort -n -k1,1 -k2,2)
}

# Starts the jobs, runs the chosen algorithm, and makes sure nothing is left.
run_algorithm() {
    local alg=$1
    gantt_reset
    if (( VERBOSE )); then
        echo
        echo " ===== $(algorithm_title "$alg") ====="
    fi
    launch_jobs
    case $alg in
        FCFS)     schedule_fcfs ;;
        SJF)      schedule_sjf ;;
        PRIORITY) schedule_priority ;;
        SRTF)     schedule_srtf ;;
        RR)       schedule_rr ;;
        MLFQ)     schedule_mlfq ;;
    esac
    cleanup_jobs
}

# ---------- 1. First Come First Served (non-preemptive) ----------
schedule_fcfs() {
    local i
    sort_by_arrival
    for i in "${ORDER[@]}"; do
        rel_now
        (( JOB_ARRIVAL[i] > REL )) && idle_until "${JOB_ARRIVAL[$i]}"
        run_slice "$i" 0 0
    done
}

# ---------- 2. Shortest Job First (non-preemptive) ----------
schedule_sjf() {
    local i best
    while (( DONE_COUNT < NJOBS )); do
        rel_now
        best=-1
        for (( i = 0; i < NJOBS; i++ )); do
            (( JOB_DONE[i] || JOB_ARRIVAL[i] > REL )) && continue
            if (( best < 0 || JOB_BURST[i] < JOB_BURST[best] ||
                  (JOB_BURST[i] == JOB_BURST[best] && JOB_ARRIVAL[i] < JOB_ARRIVAL[best]) )); then
                best=$i
            fi
        done
        if (( best < 0 )); then
            next_arrival_time
            idle_until "$NEXT_ARRIVAL"
            continue
        fi
        run_slice "$best" 0 0
    done
}

# ---------- 3. Priority (preemptive) ----------
# 1 = highest priority. The running job is stopped as soon as a job
# with a higher priority arrives or comes back from I/O.

# Time when the next job with priority better than $1 becomes ready (-1 = never)
next_higher_priority_event() {
    local p=$1 i t
    HP_EVENT=-1
    for (( i = 0; i < NJOBS; i++ )); do
        (( JOB_DONE[i] || JOB_PRIO[i] >= p )) && continue
        t=${JOB_ARRIVAL[$i]}
        (( t <= REL )) && t=${JOB_READY_AT[$i]}
        if (( t > REL )) && (( HP_EVENT < 0 || t < HP_EVENT )); then
            HP_EVENT=$t
        fi
    done
}

# Priority used for the decision. With aging, a job that has been
# waiting gains 1 level for every AGING_MS of waiting (never above 1),
# so low-priority jobs cannot starve.
effective_priority() {
    local i=$1 p=${JOB_PRIO[$1]} waited
    if (( AGING )); then
        waited=$(( REL - JOB_LAST[i] ))
        (( waited > 0 )) && p=$(( p - waited / AGING_MS ))
        (( p < 1 )) && p=1
    fi
    EFF=$p
}

schedule_priority() {
    local i best best_eff limit
    while (( DONE_COUNT < NJOBS )); do
        rel_now
        best=-1
        for (( i = 0; i < NJOBS; i++ )); do
            job_ready "$i" || continue
            effective_priority "$i"
            if (( best < 0 || EFF < best_eff ||
                  (EFF == best_eff && JOB_ARRIVAL[i] < JOB_ARRIVAL[best]) )); then
                best=$i; best_eff=$EFF
            fi
        done
        if (( best < 0 )); then
            next_event_time
            idle_until "$NEXT_EVENT"
            continue
        fi
        if (( AGING && best_eff < JOB_PRIO[best] )); then
            log_event "${JOB_NAME[$best]} aged: priority ${JOB_PRIO[$best]} -> $best_eff"
        fi
        next_higher_priority_event "$best_eff"
        limit=0
        if (( HP_EVENT >= 0 )); then
            limit=$(( HP_EVENT - REL ))
            (( limit < 20 )) && limit=20
        fi
        # with aging, priorities change over time, so decide again every AGING_MS
        if (( AGING )) && (( limit == 0 || limit > AGING_MS )); then
            limit=$AGING_MS
        fi
        run_slice "$best" "$limit" 1
    done
}

# ---------- 4. Shortest Remaining Time First (preemptive SJF) ----------
# Remaining time = burst - CPU time already given (JOB_RAN).
# The running job is stopped when a new job arrives, because the new
# job may be shorter than what is left of the running one.
schedule_srtf() {
    local i best rem best_rem limit
    while (( DONE_COUNT < NJOBS )); do
        rel_now
        best=-1
        for (( i = 0; i < NJOBS; i++ )); do
            job_ready "$i" || continue
            rem=$(( JOB_BURST[i] - JOB_RAN[i] ))
            (( rem < 0 )) && rem=0
            if (( best < 0 || rem < best_rem ||
                  (rem == best_rem && JOB_ARRIVAL[i] < JOB_ARRIVAL[best]) )); then
                best=$i; best_rem=$rem
            fi
        done
        if (( best < 0 )); then
            next_event_time
            idle_until "$NEXT_EVENT"
            continue
        fi
        next_event_time          # next arrival or a job returning from I/O
        limit=0
        if (( NEXT_EVENT >= 0 )); then
            limit=$(( NEXT_EVENT - REL ))
            (( limit < 20 )) && limit=20
        fi
        run_slice "$best" "$limit" 1
    done
}

# ---------- 5. Round Robin ----------
# Ready queue RQ holds job numbers. New arrivals join the queue before
# the job whose time slice just ended goes back to the end.
schedule_rr() {
    local i p pos r
    local RQ=() ADDED=()
    for (( i = 0; i < NJOBS; i++ )); do ADDED[$i]=0; done
    sort_by_arrival

    while (( DONE_COUNT < NJOBS )); do
        rel_now
        for i in "${ORDER[@]}"; do
            if (( !ADDED[i] && JOB_ARRIVAL[i] <= REL )); then RQ+=("$i"); ADDED[$i]=1; fi
        done

        pos=-1
        for (( p = 0; p < ${#RQ[@]}; p++ )); do
            if (( JOB_READY_AT[RQ[p]] <= REL )); then pos=$p; break; fi
        done
        if (( pos < 0 )); then
            next_event_time
            idle_until "$NEXT_EVENT"
            continue
        fi

        i=${RQ[$pos]}
        RQ=("${RQ[@]:0:pos}" "${RQ[@]:pos+1}")
        run_slice "$i" "$QUANTUM" 1
        r=$?

        rel_now
        for p in "${ORDER[@]}"; do
            if (( !ADDED[p] && JOB_ARRIVAL[p] <= REL )); then RQ+=("$p"); ADDED[$p]=1; fi
        done
        (( r != 0 )) && RQ+=("$i")
    done
}

# ---------- 6. Multilevel Feedback Queue ----------
# Level 0: quantum = Q     Level 1: quantum = 2Q     Level 2: FCFS
# Rules:
#  - a new job starts at level 0
#  - a job that uses its full quantum moves one level down
#  - a job that blocks for I/O before its quantum ends stays at its level
#  - a job at a lower level is stopped when a job enters a higher level
#  - every BOOST_MS all jobs move back to level 0 (no starvation)
# MQ holds the job numbers in queue order; LEVEL[i] is the job's queue.
schedule_mlfq() {
    local i p pos best lvl q limit cut r t pe
    local MQ=() ADDED=() LEVEL=() last_boost=0
    for (( i = 0; i < NJOBS; i++ )); do ADDED[$i]=0; LEVEL[$i]=0; done
    sort_by_arrival

    while (( DONE_COUNT < NJOBS )); do
        rel_now
        for i in "${ORDER[@]}"; do
            if (( !ADDED[i] && JOB_ARRIVAL[i] <= REL )); then MQ+=("$i"); ADDED[$i]=1; LEVEL[$i]=0; fi
        done

        if (( REL - last_boost >= BOOST_MS )); then
            for i in "${MQ[@]}"; do LEVEL[$i]=0; done
            last_boost=$REL
            log_event "Priority boost: all jobs moved back to level 0"
        fi

        # pick the first ready job from the highest level
        pos=-1
        for lvl in 0 1 2; do
            for (( p = 0; p < ${#MQ[@]}; p++ )); do
                i=${MQ[$p]}
                if (( LEVEL[i] == lvl && JOB_READY_AT[i] <= REL )); then pos=$p; break 2; fi
            done
        done
        if (( pos < 0 )); then
            next_event_time
            idle_until "$NEXT_EVENT"
            continue
        fi

        best=${MQ[$pos]}
        MQ=("${MQ[@]:0:pos}" "${MQ[@]:pos+1}")
        lvl=${LEVEL[$best]}
        case $lvl in
            0) q=$QUANTUM ;;
            1) q=$(( QUANTUM * 2 )) ;;
            2) q=0 ;;
        esac

        # a lower-level job is stopped when a job enters a higher level
        limit=$q; cut=0
        if (( lvl > 0 )); then
            pe=-1
            for (( i = 0; i < NJOBS; i++ )); do
                (( JOB_DONE[i] || i == best )) && continue
                t=-1
                if (( JOB_ARRIVAL[i] > REL )); then t=${JOB_ARRIVAL[$i]}
                elif (( LEVEL[i] < lvl && JOB_READY_AT[i] > REL )); then t=${JOB_READY_AT[$i]}
                fi
                (( t > 0 )) && (( pe < 0 || t < pe )) && pe=$t
            done
            if (( pe >= 0 )); then
                t=$(( pe - REL )); (( t < 20 )) && t=20
                if (( q == 0 || t < q )); then limit=$t; cut=1; fi
            fi
        fi

        run_slice "$best" "$limit" 1
        r=$?

        rel_now
        for i in "${ORDER[@]}"; do
            if (( !ADDED[i] && JOB_ARRIVAL[i] <= REL )); then MQ+=("$i"); ADDED[$i]=1; LEVEL[$i]=0; fi
        done
        case $r in
            1) if (( !cut && lvl < 2 )); then
                   LEVEL[$best]=$(( lvl + 1 ))
                   log_event "${JOB_NAME[$best]} used its full quantum -> moved down to level $(( lvl + 1 ))"
               fi
               MQ+=("$best") ;;
            2) MQ+=("$best") ;;      # blocked on I/O: stays at the same level
        esac
    done
}
