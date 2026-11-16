#ifndef F7_ULR_GATE_H
#define F7_ULR_GATE_H

#include <poll.h>
#include <stdio.h>
#include <unistd.h>

/* Pause the NAS driver only; Diameter remains owned by the independent peers. */
static int f7_wait_ulr_gate(int timeout_ms)
{
    struct pollfd input = { .fd = STDIN_FILENO, .events = POLLIN };
    char release;

    if (timeout_ms <= 0 ||
        fputs("\nF7_TRIGGER_ULR_READY\n", stdout) == EOF || fflush(stdout) != 0)
        return -1;
    if (poll(&input, 1, timeout_ms) != 1 || !(input.revents & POLLIN))
        return -1;
    return read(STDIN_FILENO, &release, 1) == 1 && release == 'C' ? 0 : -1;
}

#endif
