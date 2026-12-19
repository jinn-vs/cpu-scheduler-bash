# CPU Scheduler for Real Linux Processes (Bash)

A CPU scheduler written in Bash that schedules **real Linux processes**, not simulated numbers.
It starts real jobs, pauses them with `SIGSTOP`, and gives each one the CPU with `SIGCONT`
according to the chosen algorithm. It measures the real waiting, turnaround and response times,
and shows the results in a terminal GUI, a coloured Gantt chart and visual HTML reports.

![Main menu](docs/gui_main_menu.png)

## Features

- **6 scheduling algorithms:** FCFS, SJF, SRTF, Priority (with optional aging), Round Robin, and
  a 3-level Multilevel Feedback Queue
- **Real processes:** every job is a real child process controlled with signals
- **I/O awareness:** a job that goes to sleep (waiting for I/O) gives up the CPU under the preemptive algorithms
- **Live process monitor:** watch each job move between Running, Stopped and Sleeping in a second terminal
- **Comparison mode:** runs the same jobs under all 6 algorithms and ranks them
- **Linux comparison:** compares our Priority scheduler with the Linux scheduler using `nice`
- **Terminal GUI** (whiptail): menus, forms, progress bar
- **Visual reports:** coloured Gantt chart in the terminal plus HTML reports with charts
- **Safe cleanup:** no zombie or orphan processes, even after Ctrl+C

| Run report | Algorithm comparison |
| --- | --- |
| ![Run report](docs/run_report.png) | ![Comparison](docs/comparison.png) |

## Quick start (Ubuntu / WSL)

```bash
sudo apt install g++ whiptail
git clone https://github.com/<your-username>/cpu-scheduler-bash.git
cd cpu-scheduler-bash
bash setup.sh        # compiles the C++ workload program
./scheduler.sh       # opens the GUI
```

Other ways to run it:

```bash
./scheduler.sh --text                         # simple text menu
./scheduler.sh --run RR jobs/sample_jobs.txt  # FCFS SJF SRTF PRIORITY RR MLFQ
./scheduler.sh --run ALL jobs/io_heavy.txt    # compare all algorithms
./scheduler.sh --run LINUX jobs/cpu_only.txt  # our Priority vs Linux nice
./scheduler.sh --monitor                      # live monitor (run in a second terminal)
```

Use a terminal window of at least 100 x 30.

## How it works

```
 User  ->  GUI / menus (gui.sh, visual.sh)
       ->  Algorithms decide who runs next (algorithms.sh, analysis.sh)
       ->  Process control sends SIGCONT / SIGSTOP, calls wait (process_control.sh)
       ->  Linux kernel  ->  real job processes (workload.cpp)
```

1. **Create:** each job is started in the background with `&`. The child first stops itself
   (`kill -STOP $BASHPID`) and then runs the program with `exec`, which keeps the same PID, so no
   job uses the CPU before the scheduler allows it.
2. **Decide:** the algorithm picks the next job and how long it may run.
3. **Run:** the scheduler sends `SIGCONT`, then checks the job's state every 20 ms by reading
   `/proc/<pid>/stat`. It sends `SIGSTOP` when the time slice ends.
4. **Block:** if the job's state becomes `S` (sleeping), it is waiting for I/O, so preemptive
   algorithms take the CPU back.
5. **Finish:** a finished job becomes a zombie until the parent calls `wait`, which the scheduler
   does straight away.

**Exact burst times:** the C++ workload measures its own CPU time with `clock()`, so time spent
stopped is not counted. A job with a 1000 ms burst always uses exactly 1000 ms of CPU.

**Metrics:** Turnaround = finish − arrival · Waiting = turnaround − burst · Response = first run − arrival

### Algorithms

| Algorithm | Type | Rule |
| --- | --- | --- |
| FCFS | non-preemptive | in order of arrival |
| SJF | non-preemptive | shortest burst first |
| SRTF | preemptive | shortest remaining time first; decides again when a job arrives |
| Priority | preemptive | 1 = highest. With aging, a waiting job gains 1 level every 500 ms, so no job starves |
| Round Robin | preemptive | one time quantum each, then back of the queue |
| MLFQ | preemptive | levels Q / 2Q / FCFS. Uses the full quantum → moves down. Blocks for I/O → stays. Boost to the top level every 5 s |

## Project structure

```
scheduler.sh            entry point and text menu
setup.sh                compiles the workload
workload/workload.cpp   test job: cpu / io / mixed
lib/jobs.sh             job entry, file loading, input checks
lib/process_control.sh  start, pause, resume, wait, cleanup
lib/metrics.sh          results, live monitor, reports, Linux comparison
lib/algorithms.sh       the 6 scheduling algorithms
lib/analysis.sh         context switches, comparison mode
lib/gui.sh              whiptail GUI
lib/visual.sh           colours, Gantt chart, HTML reports
jobs/                   sample job files
reports/                generated reports (not committed)
```

### Job file format

```
# name  type   arrival_ms  burst_ms  priority (1 = highest)
P1      cpu    0           2000      3
P2      io     300         800       1
```

Types: `cpu` (uses the CPU non-stop), `io` (100 ms CPU, then 300 ms sleep), `mixed` (300 ms CPU,
then 100 ms sleep).

## Tech

Bash, C++ (g++), whiptail, Linux signals (`SIGSTOP`, `SIGCONT`, `SIGTERM`), `/proc`, `ps`, `nice`,
`taskset`, HTML/CSS for reports.

## Author

**Muhammad Ali Qamer**

This started as a group project for the CSC322 Operating Systems Lab, with Javeria Zulfikar and
Saim Sohail.

## License

MIT
