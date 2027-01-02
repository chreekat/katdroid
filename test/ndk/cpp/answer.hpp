#pragma once
#include <stdexcept>
#include <string>

struct NoAnswer : std::runtime_error {
    explicit NoAnswer(const std::string &question);
    ~NoAnswer() override;
};

// Throws NoAnswer for an empty question.
int answer(const std::string &question);
