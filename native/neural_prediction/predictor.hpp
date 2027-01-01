#pragma once

#include <cstddef>
#include <vector>

namespace neural {

// Matrices are input-major: w1[input * b1.size() + hidden].
struct Weights {
    std::size_t input_size = 0;
    std::vector<float> w1, b1, w2, b2, w3;
    float b3 = 0;
};

// One instance per worker. The two hidden buffers are reused between calls.
class Predictor {
public:
    explicit Predictor(Weights weights);
    double predict(const float* input, std::size_t count);

private:
    Weights weights_;
    std::vector<float> first_, second_;
};

}  // namespace neural
