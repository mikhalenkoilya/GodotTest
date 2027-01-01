#include "battle_grid.hpp"

#include <algorithm>
#include <limits>
#include <stdexcept>

namespace neural {
namespace {
constexpr int unreachable = 0x3fffffff;

std::size_t snapshot_size(std::size_t count, std::size_t area) {
    return 1 + count + count * count + (count ? count - 1 : 0) * area;
}
}  // namespace

int Snapshot::count() const {
    if (!size) return 0;
    const auto n = data[0];
    if (n < 0 || 1 + std::size_t(n) * (n + 1ull) > size) {
        throw std::invalid_argument("invalid path snapshot");
    }
    return n;
}

int Snapshot::distance(int i, int j) const {
    const int n = count();
    if (i < 0 || j < 0 || i >= n || j >= n) return -1;
    return data[1 + n + std::size_t(i) * n + j];
}

BattleGrid::BattleGrid(int width, const std::int32_t* costs, std::size_t size, int blocked)
    : width_(width) {
    if (width <= 0 || !size || size % width || size > std::numeric_limits<int>::max()) {
        throw std::invalid_argument("invalid terrain dimensions");
    }
    height_ = static_cast<int>(size / width);
    costs_.assign(costs, costs + size);
    neighbors_.resize(size);
    for (int v = 0; v < static_cast<int>(size); ++v) {
        if (costs[v] <= 0 || costs[v] >= unreachable) throw std::invalid_argument("invalid terrain cost");
        auto& next = neighbors_[v];
        const int x = v % width, y = v / width;
        auto link = [&](int to) {
            if (costs[to] < blocked) next.cells[next.count++] = to;
        };
        if (x > 0) link(v - 1);
        if (x + 1 < width) link(v + 1);
        if (y > 0) link(v - width);
        if (y + 1 < height_) link(v + width);
    }
}

std::vector<std::int32_t> BattleGrid::advance(const std::int32_t* cells, std::size_t n,
                                               Snapshot previous) const {
    const auto area = costs_.size();
    const auto old_count = static_cast<std::size_t>(previous.count());
    if (n > area || (previous.size && previous.size != snapshot_size(old_count, area))) {
        throw std::invalid_argument("incompatible path snapshot");
    }
    const auto* old_cells = previous.size ? previous.data + 1 : nullptr;
    std::vector<unsigned char> occupied(area), was_occupied(area);
    auto check = [area](int v) {
        if (v < 0 || std::size_t(v) >= area) throw std::invalid_argument("cell outside grid");
    };
    for (std::size_t i = 0; i < old_count; ++i) {
        check(old_cells[i]);
        was_occupied[old_cells[i]] = 1;
    }
    std::vector<std::int32_t> result(snapshot_size(n, area), unreachable);
    result[0] = static_cast<int>(n);
    for (std::size_t i = 0; i < n; ++i) {
        check(cells[i]);
        result[1 + i] = cells[i];
        occupied[cells[i]] = 1;
    }
    auto* pairs = result.data() + 1 + n;
    auto* fields = pairs + n * n;
    std::vector<int> opened, blocked, lost, invalid, queue;
    for (std::size_t i = 0; i < old_count; ++i) {
        if (!occupied[old_cells[i]]) opened.push_back(old_cells[i]);
    }
    for (std::size_t i = 0; i < n; ++i) {
        if (!was_occupied[cells[i]]) blocked.push_back(cells[i]);
    }

    // One field per source except the last covers all pairs. The acting
    // fighter never changes the roster order. Occupied cells are endpoints.
    for (std::size_t i = 0; i < n; ++i) {
        pairs[i * n + i] = 0;
        if (i + 1 == n) break;
        const int source = cells[i];
        auto* d = fields + i * area;
        queue.clear();
        // Reuse by origin even when a death changes roster indices.
        std::size_t prior = 0;
        while (prior + 1 < old_count && old_cells[prior] != source) ++prior;
        if (prior + 1 >= old_count) {
            d[source] = 0;
            queue.push_back(source);
        } else {
            const auto* old = old_cells + old_count + old_count * old_count + prior * area;
            for (std::size_t v = 0; v < area; ++v) {
                if (old[v] < 0 || old[v] > unreachable) throw std::invalid_argument("invalid previous distance");
                d[v] = old[v];
            }
            lost.clear();
            invalid.clear();
            queue = opened;
            for (int cell : blocked) if (old[cell] != unreachable) lost.push_back(cell);

            // A blocker removes outgoing edges. Invalidate descendants only
            // after every equally short incoming route has been lost.
            for (std::size_t head = 0; head < lost.size(); ++head) {
                const int u = lost[head];
                for (int v : neighbors_[u]) {
                    if (d[v] != old[u] + costs_[v]) continue;
                    bool supported = false;
                    for (int p : neighbors_[v]) {
                        if ((p == source || !occupied[p]) && d[p] == old[u]) {
                            supported = true;
                            break;
                        }
                    }
                    if (!supported) {
                        d[v] = unreachable;
                        invalid.push_back(v);
                        if (!occupied[v]) lost.push_back(v);
                    }
                }
            }
            // Seed from the surviving boundary as well as newly open cells.
            for (int v : invalid) {
                for (int p : neighbors_[v]) {
                    if (p == source || !occupied[p]) d[v] = std::min(d[v], d[p] + costs_[v]);
                }
                if (!occupied[v] && d[v] < unreachable) queue.push_back(v);
            }
        }

        // Fresh unit-cost fields use BFS. Relax again on improvements so
        // unequal boundary distances and weighted terrain remain exact.
        for (std::size_t head = 0; head < queue.size(); ++head) {
            const int u = queue[head];
            for (int v : neighbors_[u]) {
                const int cost = d[u] + costs_[v];
                if (cost < d[v]) {
                    d[v] = cost;
                    if (!occupied[v]) queue.push_back(v);
                }
            }
        }
        for (std::size_t j = i + 1; j < n; ++j) {
            const int cost = d[cells[j]];
            pairs[i*n + j] = cost == unreachable ? -1 : cost;
            // Each step pays the cost of entering the destination.
            pairs[j*n + i] = cost == unreachable ? -1 : cost + costs_[source] - costs_[cells[j]];
        }
    }
    return result;
}

}  // namespace neural
