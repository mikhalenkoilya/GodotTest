#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace neural {

// Packed snapshots are values owned by BattleState and its undo frames.
// Layout: N, N source cells, N*N directed costs, then N-1 distance fields.
struct Snapshot {
    const std::int32_t* data;
    std::size_t size;
    int count() const;
    int distance(int i, int j) const;
};

// Terrain and adjacency are immutable. Each update uses its own scratch space,
// so sibling searches can read the same grid and parent snapshot concurrently.
class BattleGrid {
public:
    BattleGrid(int width, const std::int32_t* costs, std::size_t size, int blocked);
    std::vector<std::int32_t> advance(const std::int32_t* cells, std::size_t count,
                                      Snapshot previous) const;
    std::vector<float> encode(const double* records, std::size_t length,
                              Snapshot paths) const;

private:
    struct Neighbors {
        int cells[4];
        int count = 0;
        const int* begin() const { return cells; }
        const int* end() const { return cells + count; }
    };
    int width_, height_;
    std::vector<std::int32_t> costs_;
    std::vector<Neighbors> neighbors_;
};

}  // namespace neural
