// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marcos Quirino Deida
// A stand-in for the shared ngspice library, for the loader test only: it solves nothing, the output is
// 0.9 times the input. All of its state is static, as ngspice's is, so two users of one copy disturb
// each other.
#include <ngspice/sharedspice.h>
#include <stdio.h>
#include <string.h>

enum { probes = 9, most = 1 + 2 * probes };
static const char* const names[probes] = { "outp", "outn", "inputtap", "compkey", "gatekey", "xdeess.filter_out",
                                           "faded", "xlimit.xopt4.state", "xdeess.xopt2.state" };
static SendData* data;
static SendInitData* begin;
static GetVSRCData* source;
static void* user;
static double points[1 << 16];
static int count, channels, started;

int ngSpice_Init(SendChar* a, SendStat* b, ControlledExit* c, SendData* d, SendInitData* e, BGThreadRunning* f, void* u)
{
    (void) a; (void) b; (void) c; (void) f;
    data = d; begin = e; user = u;
    return 0;
}
int ngSpice_Init_Sync(GetVSRCData* a, GetISRCData* b, GetSyncData* c, int* d, void* u)
{
    (void) b; (void) c; (void) d; (void) u;
    source = a;
    return 0;
}
int ngSpice_Circ(char** lines)
{
    channels = 1;
    for (; *lines; ++lines) if (!strncmp(*lines, "x1 ", 3)) channels = 2;
    started = 0;
    return 0;
}
bool ngSpice_SetBkpt(double t)
{
    if (count < (int) (sizeof points / sizeof *points)) points[count++] = t;
    return true;
}
static void run(void)
{
    static char text[most][64];
    static vecinfo info[most];
    static pvecinfo infos[most];
    static vecvalues value[most];
    static pvecvalues values[most];
    const int vectors = 1 + channels * probes;
    if (!started)
    {
        strcpy(text[0], "time");
        for (int ch = 0; ch < channels; ++ch)
            for (int i = 0; i < probes; ++i) snprintf(text[1 + ch * probes + i], sizeof text[0], "x%d.%s", ch, names[i]);
        for (int i = 0; i < vectors; ++i) { info[i].vecname = text[i]; infos[i] = &info[i]; values[i] = &value[i]; }
        vecinfoall all = { 0 };
        all.veccount = vectors;
        all.vecs = infos;
        begin(&all, 0, user);
        started = 1;
    }
    for (int n = 0; n < count; ++n)
    {
        memset(value, 0, sizeof value);
        value[0].creal = points[n];
        for (int ch = 0; ch < channels; ++ch)
        {
            char name[32];
            double x = 0;
            snprintf(name, sizeof name, "v.x%d.vmic", ch);
            source(&x, points[n], name, 0, user);
            value[1 + ch * probes].creal = 0.9 * x;
        }
        vecvaluesall all = { vectors, n, values };
        data(&all, vectors, 0, user);
    }
    count = 0;
}
int ngSpice_Command(char* command)
{
    if (!strncmp(command, "tran", 4) || !strncmp(command, "resume", 6)) run();
    return 0;
}
