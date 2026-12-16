#include "scan.hpp"
#include "live.hpp"
#include <cstring>
#include <sstream>
#include <stdexcept>

namespace {
uint32_t read32(const uint8_t* p) {
    uint32_t v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

struct Recording {
    int rate = 0;
    int channels = 0;
    std::span<const uint8_t> pcm;
};

Recording parse(std::span<const uint8_t> wav) {
    if (wav.size() < 12 || std::memcmp(wav.data(), "RIFF", 4) ||
        std::memcmp(wav.data() + 8, "WAVE", 4) || read32(wav.data() + 4) != wav.size() - 8)
        throw std::runtime_error("请选择完整的 WAV 录音");
    Recording audio;
    for (size_t off = 12; off + 8 <= wav.size();) {
        const auto* tag = wav.data() + off;
        size_t size = read32(tag + 4);
        off += 8;
        if (size > wav.size() - off) throw std::runtime_error("录音数据不完整");
        if (!std::memcmp(tag, "fmt ", 4)) {
            const auto* fmt = wav.data() + off;
            if (size < 16 || (read32(fmt) & 65535) != 1 || fmt[14] != 16 || fmt[15])
                throw std::runtime_error("请使用 16 位 PCM WAV 录音");
            audio.channels = read32(fmt) >> 16;
            audio.rate = read32(fmt + 4);
        } else if (!std::memcmp(tag, "data", 4)) {
            audio.pcm = wav.subspan(off, size);
        }
        off += size + (size & 1);
    }
    if (audio.channels < 1 || audio.channels > 2 || audio.rate < 8000 ||
        audio.rate > 48000 || audio.pcm.size() % (audio.channels * 2))
        throw std::runtime_error("请使用 8–48 kHz 单声道或双声道录音");
    const size_t second = audio.rate * audio.channels * 2;
    if (audio.pcm.size() < 3 * second || audio.pcm.size() > 60 * second)
        throw std::runtime_error("录音时长需在 3 至 60 秒之间");
    return audio;
}
}

std::string scanRadio(const std::string& path, std::span<const uint8_t> wav) {
    auto audio = parse(wav);
    auto session = openSession(path, audio.rate, audio.channels);
    const size_t stride = 2 * audio.channels;
    const size_t total = audio.pcm.size() / stride;
    const size_t step = audio.rate / 2;
    std::vector<int16_t> samples(step * audio.channels);
    std::ostringstream result;
    result << '[';
    bool first = true;
    for (size_t frame = 0; frame < total;) {
        size_t frames = std::min(step, total - frame);
        std::memcpy(samples.data(), audio.pcm.data() + frame * stride, frames * stride);
        session->push_interleaved_pcm16(samples.data(), frames);
        frame += frames;
        double time = double(frame) / audio.rate;
        auto snap = session->step(time);
        if (snap.state != 2 || !snap.track_n || !std::isfinite(snap.pos_sec)) continue;
        if (!first) result << ',';
        first = false;
        result << R"({"lib":)" << snap.lib_index << R"(,"id":)" << snap.track_n << R"(,"pos":)" << snap.pos_sec
               << R"(,"time":)" << time << '}';
    }
    result << ']';
    return result.str();
}

