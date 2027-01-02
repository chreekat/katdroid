#include "answer.hpp"

NoAnswer::NoAnswer(const std::string &question) : std::runtime_error("no answer to \"" + question + "\"") {}
NoAnswer::~NoAnswer() = default;

int answer(const std::string &question) {
    if (question.empty()) throw NoAnswer(question);
    return 42;
}
