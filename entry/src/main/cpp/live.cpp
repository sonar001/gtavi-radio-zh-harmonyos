#include "live.hpp"
#include <fstream>
#include <sstream>
#include <stdexcept>

std::unique_ptr<gamesub::RecognitionSession> openSession(const std::string& paths, int rate, int channels) {
    std::istringstream input(paths);
    std::vector<std::shared_ptr<gamesub::FpIndex>> indices(3);
    std::string path, error;
    for (auto& index : indices) {
        if (!std::getline(input, path)) throw std::runtime_error("缺少指纹库");
        if (path == "-") continue;
        index = std::make_shared<gamesub::FpIndex>();
        if (!index->open(path, error)) throw std::runtime_error("无法读取安装包内的指纹库");
    }
    auto session = std::make_unique<gamesub::RecognitionSession>(std::move(indices), rate, channels,
                                                                  std::vector<int>{0, 0, 1});
    std::string dialog;
    if (!std::getline(input, dialog)) throw std::runtime_error("缺少 NPC 对话配置");
    if (path != "-" && dialog != "-") {
        if (!session->attach_npc_conversations(dialog, error))
            throw std::runtime_error("NPC 上下文加载失败：" + error);
    }
    int sensitivity = 1;
    double gain = 1, silence = -65;
    if (std::getline(input, path)) {
        std::istringstream settings(path);
        if (!(settings >> sensitivity >> gain >> silence)) throw std::runtime_error("识别参数无效");
    }
    session->configure(silence, 9, 1.55, gain, 4.0);
    session->configure_advanced(sensitivity, 0);
    std::string dir;
    if (std::getline(input, dir) && !dir.empty()) {
        std::string police_index;
        if (!std::getline(input, police_index)) throw std::runtime_error("缺少警用电台索引");
        gamesub::WaveBank bank;
        if (!(input >> bank.fd >> bank.offset >> bank.length)) throw std::runtime_error("缺少警用电台模板");
        std::ifstream file(dir + "/durations.bin", std::ios::binary | std::ios::ate);
        const auto size = static_cast<std::streamoff>(file.tellg());
        if (size <= 0 || size > 16000000 || size % sizeof(double)) throw std::runtime_error("警用时长表异常");
        std::vector<double> durations(size / sizeof(double));
        file.seekg(0);
        if (!file.read(reinterpret_cast<char*>(durations.data()), size)) throw std::runtime_error("警用时长表读取失败");
        if (!session->attach_police(police_index, dir, durations, 3, error, bank))
            throw std::runtime_error("警用电台初始化失败：" + error);
        session->set_police_enabled(true);
    }
    return session;
}

Live::Live(const std::string& paths) : session(openSession(paths, 48000, 1)) {}

gamesub::StepSnapshot Live::feed(std::span<const int16_t> pcm) {
    session->push_pcm16(pcm.data(), pcm.size());
    frames += pcm.size();
    return session->step(double(frames) / 48000.0);
}

