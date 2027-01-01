#include "predictor.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <utility>

namespace neural {
namespace {

bool matrix_shape(std::size_t size, std::size_t rows, std::size_t cols) {
    return cols != 0 && size / cols == rows && size % cols == 0;
}

// GDScript reads packed floats into doubles, then rounds each updated
// hidden unit back to float32. Keep that rounding point even on FMA CPUs.
void add_row(float* values, const float* row, std::size_t width, double x) {
    for (std::size_t j = 0; j < width; ++j) {
        values[j] = static_cast<float>(values[j] + x * row[j]);
    }
}

}  // namespace

Predictor::Predictor(Weights weights) : weights_(std::move(weights)) {
    const auto& w = weights_;
    const auto inputs = w.input_size;
    if (inputs == 0 || !matrix_shape(w.w1.size(), inputs, w.b1.size()) ||
        !matrix_shape(w.w2.size(), w.b1.size(), w.b2.size()) || w.w3.size() != w.b2.size()) {
        throw std::invalid_argument("invalid neural layer dimensions");
    }
    first_.resize(w.b1.size());
    second_.resize(w.b2.size());
}

double Predictor::predict(const float* input, std::size_t count) {
    const auto& w = weights_;
    if (!input || count != w.input_size) {
        throw std::invalid_argument("expected the full encoded position");
    }
    std::copy(w.b1.begin(), w.b1.end(), first_.begin());
    std::copy(w.b2.begin(), w.b2.end(), second_.begin());

    for (std::size_t i = 0; i < count; ++i) {
        const double x = input[i];
        if (x != 0.0) {
            add_row(first_.data(), w.w1.data() + i * first_.size(), first_.size(), x);
        }
    }
    for (std::size_t i = 0; i < first_.size(); ++i) {
        if (first_[i] > 0.0f) {
            add_row(second_.data(), w.w2.data() + i * second_.size(), second_.size(), first_[i]);
        }
    }
    double z = w.b3;
    for (std::size_t j = 0; j < second_.size(); ++j) {
        z += std::max(0.0, static_cast<double>(second_[j])) * w.w3[j];
    }
    return std::clamp(std::tanh(0.5 * z), -0.999999, 0.999999);
}

}  // namespace neural
