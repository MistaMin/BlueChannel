// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marcos Quirino Deida
// How a plug-in finds and loads HQ Mode's solver library, on any system and without ngspice: a module that
// holds HQRenderer.cpp is copied, with or without a stand-in for the library, into the layouts of the plug-in
// formats, and loaded as a host loads a plug-in. Arguments: the module, the stand-in, a folder to work in.
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <vector>
#ifdef _WIN32
 #define NOMINMAX
 #include <windows.h>
#else
 #include <dlfcn.h>
#endif

namespace fs = std::filesystem;
static int failures = 0;
#define CHECK(what) do { if (!(what)) { std::printf("FAILED line %d: %s\n", __LINE__, #what); ++failures; } } while (false)

struct Module
{
    void* handle = nullptr;
    int (*available)() = nullptr;
    void* (*create)(int) = nullptr;
    int (*render)(void*, double* const*, int) = nullptr;
    const char* (*error)(void*) = nullptr;
    void (*destroy)(void*) = nullptr;

    explicit Module(const fs::path& path)
    {
#ifdef _WIN32
        handle = LoadLibraryW(path.c_str());
#else
        handle = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
#endif
        CHECK(handle != nullptr);
        if (!handle) std::exit(1);
        get(available, "hq_available"); get(create, "hq_new"); get(render, "hq_render"); get(error, "hq_error"); get(destroy, "hq_free");
    }
    template <typename F> void get(F& f, const char* name)
    {
#ifdef _WIN32
        f = reinterpret_cast<F>(reinterpret_cast<void*>(GetProcAddress(static_cast<HMODULE>(handle), name)));
#else
        f = reinterpret_cast<F>(dlsym(handle, name));
#endif
        CHECK(f != nullptr);
        if (!f) std::exit(1);
    }
};

// `blocks` blocks of a sine; every solver has its own frequency and place in time.
struct Voice
{
    const Module& module;
    void* solver;
    int channels;
    double step;
    int at = 0;
    std::vector<double> out;

    Voice(const Module& m, int ch, double frequency) : module(m), solver(m.create(ch)), channels(ch), step(2 * 3.141592653589793 * frequency / 48000) {}
    ~Voice() { module.destroy(solver); }
    void block()
    {
        double left[64], right[64];
        double* io[2] = { left, right };
        for (int i = 0; i < 64; ++i, ++at) { left[i] = 0.1 * std::sin(step * at); right[i] = 0.5 * left[i]; }
        const int ok = module.render(solver, io, 64);
        if (!ok) std::printf("%s\n", module.error(solver));
        CHECK(ok == 1);
        for (int ch = 0; ch < channels; ++ch) out.insert(out.end(), io[ch], io[ch] + 64);
    }
};

static std::vector<double> alone(const Module& m, int channels, double frequency)
{
    Voice v(m, channels, frequency);
    for (int i = 0; i < 4; ++i) v.block();
    return v.out;
}

static size_t files(const fs::path& folder)
{
    size_t n = 0;
    for ([[maybe_unused]] const auto& entry : fs::directory_iterator(folder)) ++n;
    return n;
}

int main(int argc, char** argv)
{
    if (argc != 4) return 2;
    const fs::path module = fs::absolute(argv[1]), library = fs::absolute(argv[2]);
    // A folder name as in a user's home: spaces, and letters that are not in every code page.
    const fs::path work = fs::absolute(argv[3]) / fs::path(u8"Blue Channel \u00e9\u017c\u6d4b");
    fs::remove_all(work);
    const fs::path temp = work / "temp", elsewhere = work / "elsewhere";
    const fs::path bundle = work / "bundle", single = work / "single", bare = work / "bare";
    for (const auto& folder : { temp, elsewhere, bundle, single / "Blue Channel HQ", bare }) fs::create_directories(folder);
#ifdef _WIN32
    SetEnvironmentVariableW(L"TMP", temp.c_str());
    SetEnvironmentVariableW(L"TEMP", temp.c_str());
#else
    setenv("TMPDIR", temp.c_str(), 1);
#endif
    // A library in the host's working folder is none of the plug-in's.
    fs::copy_file(library, elsewhere / library.filename());
    fs::current_path(elsewhere);

    // The library beside the binary (VST3, LV2, every macOS format) and in a folder beside it (CLAP).
    fs::copy_file(module, bundle / module.filename());
    fs::copy_file(library, bundle / library.filename());
    fs::copy_file(module, single / module.filename());
    fs::copy_file(library, single / "Blue Channel HQ" / library.filename());
    fs::copy_file(module, bare / module.filename());
    const Module a(bundle / module.filename()), b(single / module.filename()), none(bare / module.filename());
    CHECK(a.handle != b.handle);
    CHECK(a.available() == 1);
    CHECK(b.available() == 1);
    CHECK(none.available() == 0);
    {
        Voice v(none, 1, 1000);
        double left[64] {};
        double* io[2] = { left, nullptr };
        CHECK(none.render(v.solver, io, 64) == 0);
        CHECK(std::string(none.error(v.solver)).size() > 0);
    }

    const auto mono = alone(a, 1, 1000), stereo = alone(b, 2, 700);
    double peak = 0;
    for (double x : mono) peak = std::max(peak, std::abs(x));
    CHECK(peak > 1e-3);
    CHECK(alone(b, 1, 1000) == mono);
    CHECK(files(temp) == 0);
    {
        // Two tracks of one format and one of another at once: each as if it were alone.
        Voice one(a, 1, 1000), two(a, 2, 700), three(b, 1, 1000);
        for (int i = 0; i < 4; ++i) { one.block(); two.block(); three.block(); }
        CHECK(files(temp) == 4); // one for every channel
        CHECK(one.out == mono);
        CHECK(two.out == stereo);
        CHECK(three.out == mono);
    }
    CHECK(files(temp) == 0); // the private copies are gone with their owners
    if (!failures) std::printf("HQ loader: all checks passed\n");
    return failures ? 1 : 0;
}
