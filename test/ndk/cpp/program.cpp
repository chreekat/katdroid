// Uses what an app's native code does of the C++ library and of the unwinder.
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <format>
#include <fstream>
#include <iostream>
#include <memory>
#include <regex>
#include <thread>
#include <typeinfo>
#include <vector>

#include "answer.hpp"

static void expect(bool holds, const char *what) {
    if (holds) return;
    std::cerr << "not so: " << what << '\n';
    std::exit(1);
}

static std::atomic<int> ended;
struct Ends {
    int value = 1;
    ~Ends() { ended += value; }
};
static thread_local Ends own;

int main() {
    expect(answer("what?") == 42, "a library answers");
    try {
        answer("");
        expect(false, "a library throws");
    } catch (const std::exception &error) {
        expect(typeid(error) == typeid(NoAnswer), "an exception has its type in another library");
        expect(std::string(error.what()) == "no answer to \"\"", "an exception has its text");
    }

    std::vector<std::thread> threads;
    for (int i = 0; i < 4; i++) threads.emplace_back([i] { own.value += i; });
    for (auto &thread : threads) thread.join();
    expect(ended == 10, "what a thread has of its own ends with it");

    auto file = std::filesystem::temp_directory_path() / "ndk-program";
    std::ofstream(file) << std::format("{:>5}|{:.2f}", "ab", 1.5);
    std::string line;
    std::getline(std::ifstream(file) >> std::ws, line);
    expect(std::filesystem::remove(file), "a file is there");
    expect(std::regex_match(line, std::regex(R"(ab\|1\.50)")), "text is formatted, kept and matched");

    std::shared_ptr<void> shared(new int(1), [](void *p) { delete static_cast<int *>(p); });
    expect(shared.use_count() == 1, "memory is counted");
    expect(std::chrono::steady_clock::now().time_since_epoch().count() > 0, "a clock runs");
    std::cout << "C++ runs, for API " << __ANDROID_API__ << '\n';
}
