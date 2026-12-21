#include "scan.hpp"
#include <napi/native_api.h>
#include <exception>

#include "live.hpp"
#include <sstream>
#include <zlib.h>

// TaskPool can dispatch consecutive blocks to different workers.
static std::mutex guard;
static std::unique_ptr<Live> live;

static std::string processBlock(const char* paths, void* data, size_t bytes) {
    std::lock_guard lock(guard);
    if (bytes != 48000 && bytes != 96000 && bytes != 144000) throw std::runtime_error("音频帧长度错误");
    if (!live) live = std::make_unique<Live>(paths);
    auto s = live->feed({static_cast<const int16_t*>(data), bytes / 2});
    std::ostringstream out;
    out << R"({"lib":)" << s.lib_index << R"(,"id":)" << (s.state == 2 ? s.track_n : 0)
        << R"(,"pos":)" << (std::isfinite(s.pos_sec) ? s.pos_sec : 0)
        << R"(,"cost":)" << s.match_ms << R"(,"votes":)" << s.votes
        << R"(,"level":)" << (std::isfinite(s.level_db) ? s.level_db : -100) << '}';
    return out.str();
}

static napi_value closeLive(napi_env env, napi_callback_info) {
    std::lock_guard lock(guard);
    live.reset();
    napi_value value;
    napi_get_undefined(env, &value);
    return value;
}

template<bool streaming>
static napi_value recognize(napi_env env, napi_callback_info info) {
    napi_value args[2];
    size_t argc = 2, length = 0, bytes = 0;
    void* data = nullptr;
    char path[4096];
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 2 ||
        napi_get_value_string_utf8(env, args[0], path, sizeof(path), &length) != napi_ok ||
        !length || length >= sizeof(path) - 1 ||
        napi_get_arraybuffer_info(env, args[1], &data, &bytes) != napi_ok || !data) {
        napi_throw_type_error(env, nullptr, "录音或索引参数无效");
        return nullptr;
    }
    try {
        auto json = streaming ? processBlock(path, data, bytes) : scanRadio(path, {static_cast<const uint8_t*>(data), bytes});
        napi_value result;
        if (napi_create_string_utf8(env, json.data(), json.size(), &result) == napi_ok) return result;
        napi_throw_error(env, nullptr, "无法读取识别结果");
    } catch (const std::exception& e) {
        napi_throw_error(env, nullptr, e.what());
    }
    return nullptr;
}

static napi_value decodeCues(napi_env env, napi_callback_info info) {
    size_t argc = 1, size = 0;
    napi_value input, output;
    void* raw = nullptr;
    if (napi_get_cb_info(env, info, &argc, &input, nullptr, nullptr) == napi_ok && argc == 1 &&
        napi_get_arraybuffer_info(env, input, &raw, &size) == napi_ok && raw && size > 4 && size <= 2 * 1024 * 1024) {
        const auto* p = static_cast<const uint8_t*>(raw);
        const uint32_t bytes = uint32_t(p[0]) | uint32_t(p[1]) << 8 | uint32_t(p[2]) << 16 | uint32_t(p[3]) << 24;
        void* data = nullptr;
        if (bytes && bytes <= 1024 * 1024 && napi_create_arraybuffer(env, bytes, &data, &output) == napi_ok) {
            uLongf n = bytes;
            if (uncompress(static_cast<Bytef*>(data), &n, p + 4, size - 4) == Z_OK && n == bytes) return output;
        }
    }
    napi_throw_error(env, nullptr, "Invalid police subtitle group");
    return nullptr;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor methods[] = {
        {"decodeCues", nullptr, decodeCues, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"scan", nullptr, recognize<false>, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"listen", nullptr, recognize<true>, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"closeLive", nullptr, closeLive, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
    return exports;
}

static napi_module module = {1, 0, nullptr, init, "radio", nullptr, {nullptr}};
extern "C" __attribute__((constructor)) void registerRadio() {
    napi_module_register(&module);
}

