#include "grid_field.h"

#include <algorithm>
#include <cmath>
#include <queue>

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

void GridField::rebuild() {
	const int n = w_ * h_;
	std::fill(dist_.begin(), dist_.end(), UNREACHABLE);
	using Item = std::pair<int32_t, int32_t>; // (distance, cell)
	std::priority_queue<Item, std::vector<Item>, std::greater<Item>> open;
	for (int32_t g : goal_) {
		if (g >= 0 && g < n) {
			dist_[g] = 0;
			open.push({0, g});
		}
	}
	while (!open.empty()) {
		auto [d, i] = open.top();
		open.pop();
		if (d > dist_[i]) {
			continue;
		}
		const int cx = i % w_, cy = i / w_;
		for (int k = 0; k < 8; k++) {
			const int nx = cx + DX[k], ny = cy + DY[k];
			if (blocked(nx, ny)) {
				continue;
			}
			// No corner cutting past terrain.
			if (k >= 4 && (blocked(cx + DX[k], cy) || blocked(cx, cy + DY[k]))) {
				continue;
			}
			const int ni = index(nx, ny);
			int32_t step = k < 4 ? STRAIGHT : DIAGONAL;
			if (walls_[ni] != 0) {
				step += wall_cost_;
			}
			if (d + step < dist_[ni]) {
				dist_[ni] = d + step;
				open.push({d + step, ni});
			}
		}
	}
	// Downhill table: same neighbour rules as above, strict improvement only.
	for (int i = 0; i < n; i++) {
		const int cx = i % w_, cy = i / w_;
		int32_t best = i;
		int32_t best_d = blocked_[i] ? UNREACHABLE : dist_[i];
		for (int k = 0; k < 8; k++) {
			const int nx = cx + DX[k], ny = cy + DY[k];
			if (blocked(nx, ny)) {
				continue;
			}
			if (k >= 4 && (blocked(cx + DX[k], cy) || blocked(cx, cy + DY[k]))) {
				continue;
			}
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
