// ============================================================
//  workload.cpp  -  Test job used by the scheduler
//  Author : Muhammad Ali Qamer
//
//  Usage  : ./workload <cpu|io|mixed> <cpu_time_ms>
//
//  The program uses exactly <cpu_time_ms> milliseconds of CPU
//  time and then exits. It measures CPU time with clock(), so
//  the time it spends paused (SIGSTOP) is NOT counted. This is
//  why the burst time of every job is known and fixed.
//
//    cpu   : uses the CPU without stopping       (CPU-bound)
//    io    : 100 ms CPU, then sleeps 300 ms      (I/O-bound)
//    mixed : 300 ms CPU, then sleeps 100 ms      (mixed)
// ============================================================
#include <iostream>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <unistd.h>

using namespace std;

// Use the CPU for 'ms' milliseconds of CPU time
void burn(long ms)
{
    clock_t start = clock();
    volatile unsigned long x = 0;
    while ((clock() - start) * 1000 / CLOCKS_PER_SEC < ms)
    {
        for (int i = 0; i < 10000; i++)
            x += i;
    }
}

int main(int argc, char *argv[])
{
    if (argc != 3)
    {
        cerr << "Usage: " << argv[0] << " <cpu|io|mixed> <cpu_time_ms>" << endl;
        return 1;
    }

    string type = argv[1];
    long total = atol(argv[2]);
    if (total <= 0)
    {
        cerr << "cpu_time_ms must be greater than 0" << endl;
        return 1;
    }

    long cpuChunk, sleepMs;
    if (type == "cpu")
    {
        burn(total);
        return 0;
    }
    else if (type == "io")
    {
        cpuChunk = 100;
        sleepMs = 300;
    }
    else if (type == "mixed")
    {
        cpuChunk = 300;
        sleepMs = 100;
    }
    else
    {
        cerr << "Unknown job type: " << type << endl;
        return 1;
    }

    long used = 0;
    while (used < total)
    {
        long part = (total - used < cpuChunk) ? (total - used) : cpuChunk;
        burn(part);
        used += part;
        if (used < total)
            usleep(sleepMs * 1000); // waiting for "I/O"
    }
    return 0;
}
