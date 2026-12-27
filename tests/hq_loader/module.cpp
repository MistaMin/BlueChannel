// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marcos Quirino Deida
// What the loader test loads in place of a plug-in: HQRenderer behind a C interface.
#include "Plugin/HQRenderer.h"
#ifdef _WIN32
 #define EXPORT extern "C" __declspec(dllexport)
#else
 #define EXPORT extern "C" __attribute__((visibility("default")))
#endif

struct Solver { bluechannel::hq::Renderer renderer; bluechannel::model::Telemetry telemetry; };
EXPORT int hq_available() { return bluechannel::hq::Renderer::available() ? 1 : 0; }
EXPORT void* hq_new(int channels)
{
    auto* s = new Solver();
    s->renderer.prepare(48000, 64, channels);
    return s;
}
EXPORT int hq_render(void* s, double* const* io, int frames)
{
    auto& solver = *static_cast<Solver*>(s);
    return solver.renderer.render(io, frames, nullptr, 0, bluechannel::model::Controls(), 4, solver.telemetry) ? 1 : 0;
}
EXPORT const char* hq_error(void* s) { return static_cast<Solver*>(s)->renderer.error(); }
EXPORT void hq_free(void* s) { delete static_cast<Solver*>(s); }
