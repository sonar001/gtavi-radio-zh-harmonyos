#pragma once
#include "core/recognition_session.hpp"
#include <span>

std::unique_ptr<gamesub::RecognitionSession> openSession(const std::string& paths, int rate, int channels);

class Live {
public:
    explicit Live(const std::string& paths);
    gamesub::StepSnapshot feed(std::span<const int16_t> pcm);
private:
    std::unique_ptr<gamesub::RecognitionSession> session;
    uint64_t frames = 0;
};

