// On an OHOS test target: check_compact original-index hap offset length
// Additional arguments optional: wave-offset wave-length new-entries old-entries old-packets
#include "core/police_matcher.hpp"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>
using namespace gamesub;

static double benchmark(FpIndex& index, uint64_t& digest) {
    std::vector<uint32_t> scratch;
    std::vector<double> steps;
    uint32_t seed = 1;
    for (int i = 0; i < 500; ++i) {
        const auto start = std::chrono::steady_clock::now();
        for (int j = 0; j < 256; ++j) {
            seed = seed * 1664525u + 1013904223u;
            auto b = index.raw_bucket(seed >> 12, scratch);
            for (uint32_t n = 0; n < b.count; ++n) digest += b.ptr[n];
        }
        const auto end = std::chrono::steady_clock::now();
        steps.push_back(std::chrono::duration<double, std::milli>(end - start).count());
    }
    std::sort(steps.begin(), steps.end());
    std::printf("256 lookups: median %.3f ms, p95 %.3f ms\n", steps[250], steps[475]);
    return steps[250];
}

int main(int argc, char** argv) {
    if (argc != 5 && argc != 10) return 1;
    const int fd = open(argv[2], O_RDONLY);
    FpIndex old, packed;
    std::string error;
    std::string prefix = "fd:" + std::to_string(fd) + " ";
    if (fd < 0 || !old.open(argv[1], error) ||
        !packed.open(prefix + argv[3] + " " + argv[4], error)) {
        std::fprintf(stderr, "open failed %s\n", error.c_str());
        return 2;
    }
    FpIndex invalid;
    if (invalid.open(prefix + argv[3] + " 64", error)) return 3;
    std::vector<uint32_t> x, y;
    uint64_t total = 0;
    for (uint32_t h = 0; h < (1u << 20); ++h) {
        auto a = old.raw_bucket(h, x);
        auto b = packed.raw_bucket(h, y);
        if (a.count != b.count || (a.count && std::memcmp(a.ptr, b.ptr, a.count * 4))) {
            std::fprintf(stderr, "bucket mismatch %u\n", h);
            return 4;
        }
        total += a.count;
    }
    std::printf("verified %llu postings\n", static_cast<unsigned long long>(total));
    if (!total) return 5;
    uint64_t a = 0, b = 0;
    std::printf("original ");
    benchmark(old, a);
    std::printf("packed ");
    benchmark(packed, b);
    if (a != b) return 6;
    if (argc == 10) {
        DctTemplateReader compact, legacy;
        WaveBank bank{fd, std::stoull(argv[5]), std::stoull(argv[6])};
        if (!compact.open(argv[7], "", error, bank) || !legacy.open(argv[8], argv[9], error)) return 7;
        for (unsigned id : {1, 2, 988712, 988713, 988714, 988715, 988716, 1128302}) {
            auto p = compact.get(id), q = legacy.get(id);
            if (!p || !q || *p != *q) return 8;
            if (id != 988714) continue;
            const int n = 25909;
            std::vector<float> query(n);
            const int samples = 17640; // 1.60 s at 11025 Hz
            std::copy_n(p->begin(), samples, query.end() - samples);
            auto hit = PoliceMatcher::verify_band_envelope_ncc(query, *p, 1.6, true);
            if (!hit.ok || std::abs(hit.position - 1.6) > 0.01) return 9;
            std::printf("short dispatch at %.4f seconds\n", hit.position);
        }
        std::puts("waveforms identical");
    }
    close(fd);
    return 0;
}
