#include "grid_field.h"

#include <algorithm>
#include <cmath>

namespace current {

namespace {
const int DX[8] = {1, -1, 0, 0, 1, 1, -1, -1};
const int DY[8] = {0, 0, 1, -1, 1, -1, 1, -1};
} // namespace

void GridField::resize(int w, int h, float tile) {
	w_ = w;
	h_ = h;
	tile_ = tile;
	blocked_.assign(size_t(w) * h, 0);
	walls_.assign(size_t(w) * h, 0);
	dist_.assign(size_t(w) * h, UNREACHABLE);
	next_.resize(size_t(w) * h);
	costs_.clear();
	for (int i = 0; i < w * h; i++) {
		next_[i] = i;
	}
}

void GridField::set_blocked(const std::vector<uint8_t> &blocked) {
	if (blocked.size() == blocked_.size()) {
		blocked_ = blocked;
	}
}

void GridField::set_walls(const std::vector<int64_t> &walls) {
	if (walls.size() == walls_.size()) {
		walls_ = walls;
	}
}

void GridField::set_costs(const std::vector<uint8_t> &costs) {
	if (costs.empty() || std::all_of(costs.begin(), costs.end(), [](uint8_t c) { return c == 0; })) {
		costs_.clear();
	} else if (costs.size() == blocked_.size()) {
		costs_ = costs;
	}
}

void GridField::set_cost_cell(int i, uint8_t c) {
	if (costs_.empty()) {
		if (c == 0) return;
		costs_.assign(blocked_.size(), 0);
	}
	costs_[i] = c;
}

void GridField::set_goal(const std::vector<int32_t> &goal_cells) {
	goal_ = goal_cells;
}

int GridField::cell_index_of(Vec2 p) const {
	int cx = int(std::floor(p.x / tile_));
	int cy = int(std::floor(p.y / tile_));
	return in_bounds(cx, cy) ? index(cx, cy) : -1;
}

bool GridField::solid_at(Vec2 p) const {
	return solid(int(std::floor(p.x / tile_)), int(std::floor(p.y / tile_)));
}

// Dijkstra with a bucket queue (Dial's algorithm): every step costs a small
// integer, so a ring of buckets indexed by distance replaces the binary heap.
// Distances are exactly those of plain Dijkstra; only the speed differs.
void GridField::rebuild() {
	const int n = w_ * h_;
	std::fill(dist_.begin(), dist_.end(), UNREACHABLE);
	const int dirs = diagonals_ ? 8 : 4;
	const int32_t ring = DIAGONAL + WALL_COST + 255 + 1;  // larger than any single step
	if (int32_t(buckets_.size()) != ring) buckets_.assign(ring, {});
	for (auto &b : buckets_) b.clear();
	size_t pending = 0;
	for (int32_t g : goal_) {
		if (g >= 0 && g < n && dist_[g] != 0) {
			dist_[g] = 0;
			buckets_[0].push_back(g);
			pending++;
		}
	}
	for (int32_t d = 0; pending > 0; d++) {
		std::vector<int32_t> &bucket = buckets_[d % ring];
		// Cells pushed into this bucket while it is being read belong to d + ring,
		// which cannot happen (no step is that long), so index-based reading is safe.
		for (size_t q = 0; q < bucket.size(); q++) {
			const int32_t i = bucket[q];
			pending--;
			if (dist_[i] != d) continue;  // a shorter path was found after this push
			const int cx = i % w_, cy = i / w_;
			for (int k = 0; k < dirs; k++) {
				const int nx = cx + DX[k], ny = cy + DY[k];
				if (blocked(nx, ny)) continue;
				// No corner cutting past terrain.
				if (k >= 4 && (blocked(cx + DX[k], cy) || blocked(cx, cy + DY[k]))) continue;
				const int ni = index(nx, ny);
				int32_t step = k < 4 ? STRAIGHT : DIAGONAL;
				if (walls_[ni] != 0) step += WALL_COST;
				if (!costs_.empty()) step += costs_[ni];
				const int32_t nd = d + step;
				if (nd < dist_[ni] && nd <= max_distance_) {
					dist_[ni] = nd;
					buckets_[nd % ring].push_back(ni);
					pending++;
				}
			}
		}
		bucket.clear();
	}
	// Downhill table: same neighbour rules as above, strict improvement only.
	for (int i = 0; i < n; i++) {
		const int cx = i % w_, cy = i / w_;
		int32_t best = i;
		int32_t best_d = blocked_[i] ? UNREACHABLE : dist_[i];
		for (int k = 0; k < dirs; k++) {
			const int nx = cx + DX[k], ny = cy + DY[k];
			if (blocked(nx, ny)) continue;
			if (k >= 4 && (blocked(cx + DX[k], cy) || blocked(cx, cy + DY[k]))) continue;
			const int ni = index(nx, ny);
			if (dist_[ni] < best_d) {
				best_d = dist_[ni];
				best = ni;
			}
		}
		next_[i] = best;
	}
}

} // namespace current
