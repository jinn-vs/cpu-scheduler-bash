#!/bin/bash
# ============================================================
#  setup.sh - Compiles the C++ workload program
#  Author : Muhammad Ali Qamer
#  Also checks that whiptail (needed for the GUI) is installed.
# ============================================================

DIR="$(cd "$(dirname "$0")" && pwd)"

if ! command -v g++ > /dev/null; then
    echo "g++ is not installed. Install it with:"
    echo "    sudo apt update && sudo apt install g++"
    exit 1
fi

echo "Compiling workload/workload.cpp ..."
if g++ -O0 -o "$DIR/workload/workload" "$DIR/workload/workload.cpp"; then
    chmod +x "$DIR/scheduler.sh" "$DIR/setup.sh"
    mkdir -p "$DIR/reports"
    if ! command -v whiptail > /dev/null; then
        echo "Note: whiptail is not installed, so the GUI will not open. Install it with:"
        echo "    sudo apt install whiptail"
    fi
    echo "Done. Start the project with:  ./scheduler.sh"
else
    echo "Compilation failed."
    exit 1
fi
