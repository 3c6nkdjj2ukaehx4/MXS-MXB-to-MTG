// The console: where the program is, reading what is typed, and keeping the window open.
#pragma once

#include <windows.h>

#undef small // a leftover macro in the Windows headers

#include <iostream>
#include <string>

#include "common.hpp"

inline fs::path exeFolder()
{
    std::wstring buffer(32768, L'\0');
    const DWORD length = GetModuleFileNameW(nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    buffer.resize(length);
    return fs::path(buffer).parent_path();
}

// A line typed (or dragged) into the console, without surrounding quotes. False at end of input.
inline bool readLine(std::string& line)
{
    std::wstring wide;
    DWORD mode = 0;
    const HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    if (GetConsoleMode(input, &mode)) {
        // Read the console as Unicode so that folders with accented names work.
        wchar_t buffer[4096];
        DWORD read = 0;
        if (!ReadConsoleW(input, buffer, 4096, &read, nullptr) || read == 0) return false;
        wide.assign(buffer, read);
    } else {
        std::string bytes;
        if (!std::getline(std::cin, bytes)) return false;
        wide = fs::u8path(bytes).wstring();
    }
    const size_t a = wide.find_first_not_of(L" \t\r\n\"");
    const size_t b = wide.find_last_not_of(L" \t\r\n\"");
    line = a == std::wstring::npos ? "" : fs::path(wide.substr(a, b - a + 1)).u8string();
    return true;
}

// True if the console window was opened for this program alone, so it closes when the program ends.
inline bool ownsConsole()
{
    DWORD ids[2];
    return GetConsoleProcessList(ids, 2) == 1;
}

inline void pauseBeforeClosing()
{
    if (!ownsConsole()) return;
    std::cout << "\nPress Enter to close." << std::flush;
    std::string ignored;
    readLine(ignored);
}
