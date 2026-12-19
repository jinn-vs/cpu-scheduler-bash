#!/bin/bash
# ============================================================
#  visual.sh - Colours, Gantt chart and HTML visual reports
#  Author : Muhammad Ali Qamer
#
#  print_event         coloured live event log
#  print_gantt         coloured Gantt chart in the terminal
#  export_run_html     visual report of one run (opens in browser)
#  export_compare_html bar chart comparing all algorithms
# ============================================================

# Colours only when output goes to a real terminal
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then COLOR=1; else COLOR=0; fi

C_RESET=$'\e[0m'; C_BOLD=$'\e[1m'; C_DIM=$'\e[2m'
C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_CYAN=$'\e[36m'; C_BLUE=$'\e[34m'; C_MAGENTA=$'\e[35m'

# One background colour per job (job 0 = red, job 1 = green, ...)
JOB_BG=($'\e[41;97m' $'\e[42;30m' $'\e[44;97m' $'\e[43;30m' $'\e[45;97m' $'\e[46;30m')
JOB_HTML=("#e05252" "#3fae5a" "#4a78d6" "#e3b23c" "#a45bd1" "#2fb3b3")
IDLE_BG=$'\e[100;97m'

# Job number of a name (sets JOB_INDEX, -1 for IDLE)
job_index_of() {
    local i
    JOB_INDEX=-1
    for (( i = 0; i < NJOBS; i++ )); do
        [[ ${JOB_NAME[$i]} == "$1" ]] && { JOB_INDEX=$i; return; }
    done
}

# print_event <time> <message>  - colour depends on the kind of event
print_event() {
    local t=$1 msg=$2 c=""
    if (( COLOR )); then
        case $msg in
            *RUNNING*)            c=$C_GREEN ;;
            *STOPPED*)            c=$C_YELLOW ;;
            *BLOCKED*)            c=$C_CYAN ;;
            *finished*)           c=$C_BOLD$C_BLUE ;;
            *idle*)               c=$C_DIM ;;
            *level*|*aged*|*boost*) c=$C_MAGENTA ;;
        esac
        printf "  ${C_DIM}[%8ss]${C_RESET}  %s%s%s\n" "$t" "$c" "$msg" "$C_RESET"
    else
        printf "  [%8ss]  %s\n" "$t" "$msg"
    fi
}

# Prints the chart in the terminal, for example:
# +------+----------+----+
# |  P1  |    P2    | P3 |
# +------+----------+----+
# 0.0    0.5        1.5  1.8
# Every job gets its own background colour. A long chart continues
# on the next row so it always fits the screen.
print_gantt() {
    local n=${#G_LABEL[@]} k total scale w dur lab pad left right cell t txt maxw
    local border bar times col
    (( n == 0 )) && return
    total=${G_END[n-1]}
    scale=$(( (total + 69) / 70 ))      # ms per character
    (( scale < 1 )) && scale=1
    maxw=$(( $(tput cols 2> /dev/null || echo 80) - 8 ))
    (( maxw > 100 )) && maxw=100

    echo
    echo " Gantt chart (time in seconds, -- = CPU idle)"
    k=0
    while (( k < n )); do
        # start a new row of the chart
        border="+"; bar="|"; col=0
        t=${G_START[$k]}
        times=$(printf "%d.%d" $(( t / 1000 )) $(( (t % 1000) / 100 )))
        while (( k < n )); do
            lab=${G_LABEL[$k]}
            [[ $lab == IDLE ]] && lab="--"
            dur=$(( G_END[k] - G_START[k] ))
            w=$(( dur / scale ))
            (( w < ${#lab} + 2 )) && w=$(( ${#lab} + 2 ))
            (( w > maxw - 2 )) && w=$(( maxw - 2 ))
            # row full? continue on the next row
            (( col > 0 && col + w + 1 > maxw )) && break
            pad=$(( w - ${#lab} )); left=$(( pad / 2 )); right=$(( pad - left ))

            border+=$(printf '%*s' "$w" '' | tr ' ' '-')"+"
            cell=$(printf '%*s%s%*s' "$left" '' "$lab" "$right" '')
            if (( COLOR )); then
                if [[ $lab == "--" ]]; then cell="$IDLE_BG$cell$C_RESET"
                else job_index_of "$lab"; cell="${JOB_BG[JOB_INDEX % 6]}$cell$C_RESET"; fi
            fi
            bar+="$cell|"

            # time label under the right edge of the block (skipped if no room)
            col=$(( col + w + 1 ))
            t=${G_END[$k]}
            txt=$(printf "%d.%d" $(( t / 1000 )) $(( (t % 1000) / 100 )))
            if (( ${#times} < col )); then
                times+=$(printf '%*s' $(( col - ${#times} )) '')$txt
            fi
            (( k++ ))
        done
        echo " $border"
        echo " $bar"
        echo " $border"
        echo " $times"
    done
}

# ---------- HTML reports ----------
html_header() {
    cat <<EOF
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>$1</title>
<style>
 body{font-family:Segoe UI,Arial,sans-serif;margin:30px;color:#222;max-width:1000px}
 h1{font-size:22px;margin-bottom:4px} h2{font-size:17px;margin-top:28px;border-bottom:2px solid #ddd;padding-bottom:4px}
 .sub{color:#666;font-size:13px}
 table{border-collapse:collapse;font-size:14px;margin-top:8px}
 th,td{border:1px solid #ccc;padding:5px 10px;text-align:right} th{background:#f0f0f0}
 td:first-child,th:first-child{text-align:left}
 .gantt{display:flex;height:42px;border:1px solid #333;margin-top:10px}
 .seg{display:flex;align-items:center;justify-content:center;color:#fff;font-size:12px;font-weight:bold;
      border-right:1px solid #fff;overflow:hidden;white-space:nowrap}
 .axis{position:relative;height:18px;font-size:11px;color:#555}
 .axis span{position:absolute;transform:translateX(-50%)}
 .bar{height:22px;border-radius:3px;background:#4a78d6;color:#fff;font-size:12px;padding-left:6px;line-height:22px;white-space:nowrap}
 .best{background:#3fae5a}
 .cards{display:flex;gap:12px;flex-wrap:wrap;margin-top:10px}
 .card{border:1px solid #ddd;border-radius:6px;padding:10px 14px;min-width:120px}
 .card b{display:block;font-size:20px}
</style></head><body>
<h1>$1</h1>
<div class="sub">CPU Scheduler for Real Linux Processes &middot; Muhammad Ali Qamer &middot; $(date)</div>
EOF
}

# Opens a file in the Windows browser (WSL) or the Linux browser
open_in_browser() {
    local file=$1
    if command -v wslview > /dev/null; then
        wslview "$file" > /dev/null 2>&1 &
    elif command -v explorer.exe > /dev/null && command -v wslpath > /dev/null; then
        explorer.exe "$(wslpath -w "$file")" > /dev/null 2>&1 &
    elif command -v xdg-open > /dev/null; then
        xdg-open "$file" > /dev/null 2>&1 &
    else
        return 1
    fi
}

# Visual report of the last run (call after compute_results)
export_run_html() {
    local alg=$1 file k i lab color dur pct left
    mkdir -p "$REPORT_DIR"
    file="$REPORT_DIR/visual_$(date +%Y-%m-%d_%H-%M-%S)_${alg//[^A-Za-z0-9]/_}.html"
    {
        html_header "$alg - Scheduling Report"
        echo "<div class=\"cards\">"
        echo "<div class=\"card\">Avg waiting<b>$AVG_WT ms</b></div>"
        echo "<div class=\"card\">Avg turnaround<b>$AVG_TAT ms</b></div>"
        echo "<div class=\"card\">Avg response<b>$AVG_RT ms</b></div>"
        echo "<div class=\"card\">CPU utilization<b>$UTIL %</b></div>"
        echo "<div class=\"card\">Context switches<b>$CONTEXT_SWITCHES</b></div>"
        echo "<div class=\"card\">Throughput<b>$THROUGHPUT /s</b></div>"
        echo "</div>"

        echo "<h2>Gantt chart</h2><div class=\"gantt\">"
        for (( k = 0; k < ${#G_LABEL[@]}; k++ )); do
            lab=${G_LABEL[$k]}
            dur=$(( G_END[k] - G_START[k] ))
            pct=$(( dur * 10000 / MAKESPAN ))
            if [[ $lab == IDLE ]]; then color="#999"; lab="idle"
            else job_index_of "$lab"; color=${JOB_HTML[JOB_INDEX % 6]}; fi
            printf '<div class="seg" style="width:%d.%02d%%;background:%s" title="%s: %d-%d ms">%s</div>\n' \
                   $(( pct / 100 )) $(( pct % 100 )) "$color" "$lab" "${G_START[$k]}" "${G_END[$k]}" "$lab"
        done
        echo "</div><div class=\"axis\">"
        for (( k = 0; k <= 10; k++ )); do
            left=$(( k * 10 ))
            echo "<span style=\"left:$left%\">$(ms_to_sec $(( MAKESPAN * k / 10 )))s</span>"
        done
        echo "</div>"

        echo "<h2>Results per job (ms)</h2><table>"
        echo "<tr><th>Job</th><th>Type</th><th>Arrival</th><th>Burst</th><th>Priority</th><th>Finish</th><th>Turnaround</th><th>Waiting</th><th>Response</th></tr>"
        for (( i = 0; i < NJOBS; i++ )); do
            printf '<tr><td><span style="color:%s">&#9632;</span> %s</td><td>%s</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td><td>%d</td></tr>\n' \
                "${JOB_HTML[i % 6]}" "${JOB_NAME[$i]}" "${JOB_TYPE[$i]}" "${JOB_ARRIVAL[$i]}" "${JOB_BURST[$i]}" \
                "${JOB_PRIO[$i]}" "${JOB_FINISH[$i]}" "${RES_TAT[$i]}" "${RES_WT[$i]}" "${RES_RT[$i]}"
        done
        echo "</table></body></html>"
    } > "$file"
    LAST_HTML=$file
}

# Bar chart of the comparison. Reads rows "wt|tat|rt|cs|util|name" from stdin.
export_compare_html() {
    local file max=1 wt tat rt cs util name rows=() r w first=1 cls
    mkdir -p "$REPORT_DIR"
    file="$REPORT_DIR/visual_$(date +%Y-%m-%d_%H-%M-%S)_COMPARISON.html"
    while IFS= read -r r; do rows+=("$r"); done
    for r in "${rows[@]}"; do (( ${r%%|*} > max )) && max=${r%%|*}; done
    {
        html_header "Comparison of Scheduling Algorithms"
        echo "<h2>Average waiting time (lower is better)</h2>"
        echo "<table style=\"width:100%\">"
        for r in "${rows[@]}"; do
            IFS='|' read -r wt tat rt cs util name <<< "$r"
            w=$(( wt * 100 / max )); (( w < 3 )) && w=3
            (( first )) && cls="bar best" || cls="bar"
            echo "<tr><td style=\"width:230px\">$name</td><td style=\"text-align:left\"><div class=\"$cls\" style=\"width:$w%\">$wt ms</div></td></tr>"
            first=0
        done
        echo "</table>"
        echo "<h2>All results (ms)</h2><table>"
        echo "<tr><th>Algorithm</th><th>Avg waiting</th><th>Avg turnaround</th><th>Avg response</th><th>Context switches</th><th>CPU %</th></tr>"
        for r in "${rows[@]}"; do
            IFS='|' read -r wt tat rt cs util name <<< "$r"
            echo "<tr><td>$name</td><td>$wt</td><td>$tat</td><td>$rt</td><td>$cs</td><td>$util</td></tr>"
        done
        echo "</table><p class=\"sub\">Jobs used:</p><table><tr><th>Job</th><th>Type</th><th>Arrival</th><th>Burst</th><th>Priority</th></tr>"
        for (( r = 0; r < NJOBS; r++ )); do
            echo "<tr><td>${JOB_NAME[$r]}</td><td>${JOB_TYPE[$r]}</td><td>${JOB_ARRIVAL[$r]}</td><td>${JOB_BURST[$r]}</td><td>${JOB_PRIO[$r]}</td></tr>"
        done
        echo "</table></body></html>"
    } > "$file"
    LAST_HTML=$file
}
