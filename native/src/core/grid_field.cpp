#include "grid_field.h"

#include <algorithm>
#include <cmath>
#include <functional>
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
	costs_.clear();
	for (int i = 0; i < w * h; i++) {
		next_[i] = i;
	}
	full_ = true;
	cheaper_.clear();
	opened_.clear();
}

void GridField::note_cost_change(int i, int32_t before, int32_t after) {
	if (after > before) full_ = true;
	else if (after < before && !full_) cheaper_.push_back(i);
}

void GridField::set_blocked_cell(int i, bool b) {
	const uint8_t v = b ? 1 : 0;
	if (blocked_[i] == v) return;
	if (v) full_ = true;
	else if (!full_) opened_.push_back(i);
	blocked_[i] = v;
}

void GridField::set_wall_cell(int i, int64_t handle) {
	const int32_t before = enter_cost(i);
	walls_[i] = handle;
	note_cost_change(i, before, enter_cost(i));
}

// The whole-array setters compare with what is there, so update() can repair
// just the cells that changed.
void GridField::set_blocked(const std::vector<uint8_t> &blocked) {
	if (blocked.size() != blocked_.size()) return;
	for (size_t i = 0; i < blocked.size() && !full_; i++) {
		if ((blocked[i] != 0) != (blocked_[i] != 0)) set_blocked_cell(int(i), blocked[i] != 0);
	}
	blocked_ = blocked;
}

void GridField::set_walls(const std::vector<int64_t> &walls) {
	if (walls.size() != walls_.size()) return;
	for (size_t i = 0; i < walls.size() && !full_; i++) {
		if ((walls[i] != 0) != (walls_[i] != 0)) set_wall_cell(int(i), walls[i]);
	}
	walls_ = walls;
}

void GridField::set_costs(const std::vector<uint8_t> &costs) {
	const bool none = costs.empty() || std::all_of(costs.begin(), costs.end(), [](uint8_t c) { return c == 0; });
	if (!none && costs.size() != blocked_.size()) return;
	for (size_t i = 0; i < blocked_.size() && !full_; i++) {
		const int32_t before = costs_.empty() ? 0 : costs_[i], after = none ? 0 : costs[i];
		note_cost_change(int(i), before, after);
	}
	if (none) costs_.clear();
	else costs_ = costs;
}

void GridField::set_cost_cell(int i, uint8_t c) {
	if (costs_.empty()) {
		if (c == 0) return;
		costs_.assign(blocked_.size(), 0);
	}
	note_cost_change(i, costs_[i], c);
	costs_[i] = c;
}

void GridField::set_goal(const std::vector<int32_t> &goal_cells) {
	if (goal_cells != goal_) full_ = true;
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
	for (int i = 0; i < n; i++) compute_next(i);
	full_ = false;
	cheaper_.clear();
	opened_.clear();
	last_changed_ = size_t(n);
}

// Downhill table: same neighbour rules as the search, strict improvement only.
// A pure function of the distances and terrain around cell i.
void GridField::compute_next(int i) {
	const int dirs = diagonals_ ? 8 : 4;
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

int GridField::update() {
	if (full_) {
		rebuild();
		return 2;
	}
	if (cheaper_.empty() && opened_.empty()) {
		last_changed_ = 0;
		return 0;
	}
	return repair() ? 1 : 2;
}

void GridField::hand_off(GridField &job) {
	job = *this;
	full_ = false;
	cheaper_.clear();
	opened_.clear();
}

void GridField::adopt(GridField &job) {
	dist_.swap(job.dist_);
	next_.swap(job.next_);
	last_changed_ = job.last_changed_;
}

// Every change since the last build only lowered the cost of entering a cell
// or opened terrain, so distances can only fall. Re-relax the changed cells
// (and, for opened terrain, its neighbours, whose corner rules changed) from
// their neighbours' settled distances, then run Dijkstra outward from every
// cell that improved. Dijkstra's distances are unique, so they equal a full
// rebuild's; the downhill table is recomputed around every cell that changed.
bool GridField::repair() {
	const int dirs = diagonals_ ? 8 : 4;
	using Item = std::pair<int32_t, int32_t>;  // (distance, cell)
	std::priority_queue<Item, std::vector<Item>, std::greater<Item>> q;
	std::vector<int32_t> touched;
	// A change that reaches much of the map is cheaper as a plain rebuild,
	// whose bucket queue beats the heap.
	const size_t limit = size_t(w_) * h_ / 6 + 64;
	// Best distance into v through any valid edge u -> v.
	auto relax = [&](int v) {
		if (blocked_[v]) return;
		const int vx = v % w_, vy = v / w_;
		int32_t best = dist_[v];
		for (int k = 0; k < dirs; k++) {
			const int ux = vx - DX[k], uy = vy - DY[k];
			if (!in_bounds(ux, uy)) continue;
			const int u = index(ux, uy);
			if (dist_[u] >= UNREACHABLE) continue;
			if (k >= 4 && (blocked(ux + DX[k], uy) || blocked(ux, uy + DY[k]))) continue;
			const int32_t nd = dist_[u] + (k < 4 ? STRAIGHT : DIAGONAL) + enter_cost(v);
			if (nd < best && nd <= max_distance_) best = nd;
		}
		if (best < dist_[v]) {
			dist_[v] = best;
			q.push({best, v});
			touched.push_back(v);
		}
	};
	for (int32_t c : cheaper_) relax(c);
	for (int32_t c : opened_) {
		const int cx = c % w_, cy = c / w_;
		relax(c);
		for (int k = 0; k < 8; k++)
			if (in_bounds(cx + DX[k], cy + DY[k])) relax(index(cx + DX[k], cy + DY[k]));
	}
	while (!q.empty()) {
		const auto [d, i] = q.top();
		q.pop();
		if (dist_[i] != d) continue;
		const int cx = i % w_, cy = i / w_;
		for (int k = 0; k < dirs; k++) {
			const int nx = cx + DX[k], ny = cy + DY[k];
			if (blocked(nx, ny)) continue;
			if (k >= 4 && (blocked(cx + DX[k], cy) || blocked(cx, cy + DY[k]))) continue;
			const int ni = index(nx, ny);
			const int32_t nd = d + (k < 4 ? STRAIGHT : DIAGONAL) + enter_cost(ni);
			if (nd < dist_[ni] && nd <= max_distance_) {
				dist_[ni] = nd;
				q.push({nd, ni});
				touched.push_back(ni);
			}
		}
		if (touched.size() > limit) {
			rebuild();
			return false;
		}
	}
	// Downhill table around every changed distance and every opened cell.
	auto around = [&](int c) {
		const int cx = c % w_, cy = c / w_;
		compute_next(c);
		for (int k = 0; k < 8; k++)
			if (in_bounds(cx + DX[k], cy + DY[k])) compute_next(index(cx + DX[k], cy + DY[k]));
	};
	for (int32_t c : touched) around(c);
	for (int32_t c : opened_) around(c);
	std::sort(touched.begin(), touched.end());
	last_changed_ = size_t(std::unique(touched.begin(), touched.end()) - touched.begin());
	cheaper_.clear();
	opened_.clear();
	return true;
}

} // namespace current
