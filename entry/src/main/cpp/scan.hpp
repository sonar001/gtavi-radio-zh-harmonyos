#pragma once
#include <cstdint>
#include <span>
#include <string>

std::string scanRadio(const std::string& path, std::span<const uint8_t> wav);
