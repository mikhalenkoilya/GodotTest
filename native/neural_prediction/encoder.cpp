#include "battle_grid.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace neural {
namespace {
// Raw combat values from battle_encoder.gd. Keep game rules (legal skills,
// movement range, etc.) in Godot. This code owns slot layout and normalization.
enum Field {
    Id, Friendly, Role, Path, Health, Armor, Move, Order, Counters, TempArmor,
    Reduction, Reaction, TempAttack, AttackTurns, OverrideTurns, Braced, Watching,
    Trained, Tier2, Cooldown, Focus, Damage, SafeTurns, SafeAttack, StatusCount, FieldCount
};
enum Header { Actor, FriendlyStreak, EnemyStreak, StreakCap, SafeCap, HeaderSize };
constexpr int stride = 23;
constexpr int extras_start = 24 * stride;
constexpr int streak_start = extras_start + 20;
constexpr int distances = streak_start + 2;
constexpr int input_size = distances + 24 * 23 / 2;

int integer(double value, int lower, int upper) {
    if (!(value >= lower && value <= upper) || std::trunc(value) != value) {
        throw std::invalid_argument("invalid battle record");
    }
    return static_cast<int>(value);
}

void extras(float* out, const double* u, int role) {
    switch (role) {
        case 2: // Hoplomachus
            out[0] = u[Reaction];
            out[5] = u[TempAttack] / 10;
            out[6] = u[AttackTurns] / 3;
            out[7] = u[OverrideTurns] / 3;
            break;
        case 4: out[1] = u[Reaction]; break;
        case 5: out[8] = u[Braced]; break;
        case 6: out[2] = u[Reaction]; break;
        case 7: out[9] = u[Watching]; break;
        case 8: out[3] = u[Reaction]; break;
        case 9: out[4] = u[Reaction]; break;
    }
}

void streaks(float* out, const double* u, const double* header) {
    out[0] = u[Focus] / header[StreakCap];
    out[1] = u[Damage] / header[StreakCap];
    out[2] = u[SafeTurns] / header[SafeCap];
    out[3] = u[SafeAttack];
}
}  // namespace

std::vector<float> BattleGrid::encode(const double* records, std::size_t length, Snapshot paths) const {
    if (length < HeaderSize || records[StreakCap] <= 0 || records[SafeCap] <= 0 ||
        width_ > 10 || height_ > 10) {
        throw std::invalid_argument("unsupported position");
    }
    std::vector<float> x(input_size);
    x[streak_start] = records[FriendlyStreak] / records[StreakCap];
    x[streak_start + 1] = records[EnemyStreak] / records[StreakCap];
    const int n = paths.count();
    std::array<int, 24> slots;
    slots.fill(-1);
    for (std::size_t pos = HeaderSize; pos < length;) {
        if (length - pos < FieldCount) throw std::invalid_argument("truncated fighter");
        const auto* u = records + pos;
        const int team = u[Friendly] ? 0 : 1;
        const int role = integer(u[Role], 0, 11);
        const int slot = 12 * team + role;
        if (slots[slot] >= 0) throw std::invalid_argument("duplicate fighter");
        slots[slot] = integer(u[Path], 0, n - 1);
        auto* b = x.data() + slot * stride;
        b[0] = 1;
        b[1] = u[Health] / 40;
        b[2] = u[Armor] / 40;
        b[3] = u[Move] / 5;
        b[4] = u[Id] == records[Actor];
        b[5] = u[Order] / 24;
        b[6] = u[Counters];
        b[7] = u[TempArmor] / 20;
        b[8] = u[Reduction];
        b[16] = u[Trained] || u[Tier2];
        b[17] = u[Tier2];
        b[18] = u[Cooldown] / 4;
        streaks(b + 19, u, records);
        extras(x.data() + extras_start + 10 * team, u, role);

        pos += FieldCount;
        const int effects = integer(u[StatusCount], 0, 65535);
        if (length - pos < 3u * effects) throw std::invalid_argument("truncated statuses");
        for (int j = 0; j < effects; ++j, pos += 3) {
            b[9 + integer(records[pos], 0, 5)] += records[pos + 1] / 3;
            if (records[pos + 2]) b[15] = 1;
        }
    }

    // Upper triangle in class order. Charge the destination tile.
    for (int i = 0; i < 24; ++i) {
        if (slots[i] < 0) continue;
        for (int j = i + 1; j < 24; ++j) {
            if (slots[j] < 0) continue;
            const int pair = i * (47 - i) / 2 + j - i - 1;
            const int cost = paths.distance(slots[i], slots[j]);
            x[distances + pair] = cost < 0 ? 1.0 : std::min(cost, 19) / 20.0;
        }
    }
    return x;
}

}  // namespace neural
