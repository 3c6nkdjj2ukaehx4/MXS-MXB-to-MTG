// Unpacking a track that was downloaded as a .zip, or an MX Bikes .pkz that is an ordinary zip.
// Locked and encrypted files are recognised and left alone.
#pragma once

#include <windows.h>

#undef small // a leftover macro in the Windows headers

#include <string>

#include "common.hpp"

// True for a zip archive with nothing in it encrypted.
inline bool isOpenZip(const fs::path& path)
{
    std::ifstream in(path, std::ios::binary);
    char magic[4] = {};
    if (!in.read(magic, 4) || std::memcmp(magic, "PK\3\4", 4) != 0) return false;
    // The list of contents is at the end; the record pointing to it is within the last 64 KB.
    in.seekg(0, std::ios::end);
    const std::streamoff size = in.tellg(), tail = std::min<std::streamoff>(size, 66000);
    std::vector<uint8_t> end(static_cast<size_t>(tail));
    in.seekg(size - tail);
    if (tail < 22 || !in.read(reinterpret_cast<char*>(end.data()), tail)) return false;
    auto number = [](const uint8_t* p, int bytes) {
        uint64_t n = 0;
        for (int i = bytes - 1; i >= 0; --i) n = n << 8 | p[i];
        return n;
    };
    for (size_t i = end.size() - 22 + 1; i-- > 0;) {
        if (std::memcmp(&end[i], "PK\5\6", 4) != 0) continue;
        const uint64_t length = number(&end[i + 12], 4), offset = number(&end[i + 16], 4);
        if (length == 0 || offset + length > static_cast<uint64_t>(size) || length > (64u << 20)) return false;
        std::vector<uint8_t> list(static_cast<size_t>(length));
        in.seekg(static_cast<std::streamoff>(offset));
        if (!in.read(reinterpret_cast<char*>(list.data()), static_cast<std::streamsize>(length))) return false;
        for (size_t at = 0; at + 46 <= list.size() && std::memcmp(&list[at], "PK\1\2", 4) == 0;) {
            if (list[at + 8] & 1) return false; // encrypted
            at += 46 + static_cast<size_t>(number(&list[at + 28], 2) + number(&list[at + 30], 2) + number(&list[at + 32], 2));
        }
        return true;
    }
    return false;
}

// Unpacks with the tar that comes with Windows, which refuses paths leading outside the folder.
inline bool unzip(const fs::path& archive, const fs::path& folder)
{
    wchar_t system[MAX_PATH];
    if (!GetSystemDirectoryW(system, MAX_PATH)) return false;
    const std::wstring tar = std::wstring(system) + L"\\tar.exe";
    std::wstring command = L"\"" + tar + L"\" -xf \"" + archive.wstring() + L"\" -C \"" + folder.wstring() + L"\"";
    STARTUPINFOW start = {};
    start.cb = sizeof(start);
    PROCESS_INFORMATION process = {};
    if (!CreateProcessW(tar.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &start, &process)) return false;
    WaitForSingleObject(process.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(process.hProcess, &code);
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return code == 0;
}
