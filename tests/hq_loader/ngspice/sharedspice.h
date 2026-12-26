// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marcos Quirino Deida
#pragma once
// The part of ngspice's shared-library interface that HQRenderer.cpp and stand_in.c use, for the loader
// test only. A plug-in is built with the header of the ngspice that it ships.
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef _WIN32
 #define STAND_IN_API __declspec(dllexport)
#else
 #define STAND_IN_API __attribute__((visibility("default")))
#endif
typedef struct vecvalues { char* name; double creal, cimag; bool is_scale, is_complex; } vecvalues, *pvecvalues;
typedef struct vecvaluesall { int veccount, vecindex; pvecvalues* vecsa; } vecvaluesall, *pvecvaluesall;
typedef struct vecinfo { int number; char* vecname; bool is_real; void* pdvec; void* pdvecscale; } vecinfo, *pvecinfo;
typedef struct vecinfoall { char *name, *title, *date, *type; int veccount; pvecinfo* vecs; } vecinfoall, *pvecinfoall;
typedef int(SendChar)(char*, int, void*);
typedef int(SendStat)(char*, int, void*);
typedef int(ControlledExit)(int, bool, bool, int, void*);
typedef int(SendData)(pvecvaluesall, int, int, void*);
typedef int(SendInitData)(pvecinfoall, int, void*);
typedef int(BGThreadRunning)(bool, int, void*);
typedef int(GetVSRCData)(double*, double, char*, int, void*);
typedef int(GetISRCData)(double*, double, char*, int, void*);
typedef int(GetSyncData)(double, double*, double, int, int, int, void*);
STAND_IN_API int ngSpice_Init(SendChar*, SendStat*, ControlledExit*, SendData*, SendInitData*, BGThreadRunning*, void*);
STAND_IN_API int ngSpice_Init_Sync(GetVSRCData*, GetISRCData*, GetSyncData*, int*, void*);
STAND_IN_API int ngSpice_Command(char*);
STAND_IN_API int ngSpice_Circ(char**);
STAND_IN_API bool ngSpice_SetBkpt(double);
#ifdef __cplusplus
}
#endif
