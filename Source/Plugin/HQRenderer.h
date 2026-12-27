// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marcos Quirino Deida
#pragma once
#include "Model/Controls.h"
#include "Model/Engine.h"
#include <memory>

namespace bluechannel::hq
{
// The component solver allocates and blocks. Call render ONLY when the host reports non-realtime.
// Each renderer owns an isolated simulator library, circuit, and transient history for every channel. Two
// channels in one circuit do not find their operating point (docs/HQ_MODE.md), so a compressor or gate that is
// linked across the channels cannot be solved: render returns false and error() says so.
class Renderer
{
public:
    enum Status { Idle = 0, Armed, Solving, Failed, Unavailable };
    Renderer();
    ~Renderer();
    void prepare(double sampleRate, int maxBlock, int channels);
    void restart(); // no allocation, also safe from reset()/realtime mode transitions
    bool render(double* const* io, int frames, const double* const* key, int keyChannels,
                const model::Controls&, int factor, model::Telemetry&);
    static bool compiled();
    // Whether the solver is in the build and its library is there. The first call looks for the file: not realtime.
    static bool available();
    const char* error() const;
private:
    struct Impl;
    static bool solve(Impl&, double* const* io, int frames, const double* const* key, int keyChannels,
                      const model::Controls&, int factor, model::Telemetry&);
    std::unique_ptr<Impl> impl, right; // the left or only channel, and the right one
    std::unique_ptr<model::Telemetry> rightTelemetry;
    bool stopped = false; // two channels: neither is solved after one has failed, until restart
};
}
