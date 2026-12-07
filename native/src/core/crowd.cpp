#include "crowd.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace current {

namespace {
constexpr uint32_t INDEX_BITS = 20;
constexpr uint32_t INDEX_MASK = (1u << INDEX_BITS) - 1;

inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

inline Vec2 normalized(Vec2 v) {
	float l2 = v.length_sq();
	if (l2 <= 1e-12f) {
		return {0.0f, 0.0f};
	}
	float inv = 1.0f / std::sqrt(l2);
	return {v.x * inv, v.y * inv};
}

inline bool rect_has(Vec2 pos, Vec2 size, Vec2 p, float grow) {
	return p.x >= pos.x - grow && p.y >= pos.y - grow && p.x <= pos.x + size.x + grow && p.y <= pos.y + size.y + grow;
}
} // namespace

Vec2 CrowdTarget::closest_point(Vec2 from) const {
	return {clampf(from.x, rect_pos.x, rect_pos.x + rect_size.x), clampf(from.y, rect_pos.y, rect_pos.y + rect_size.y)};
}

float Crowd::rand01() {
	// xorshift64*
	rng_ ^= rng_ >> 12;
	rng_ ^= rng_ << 25;
	rng_ ^= rng_ >> 27;
	return float((rng_ * 2685821657736338717ull) >> 40) / float(1ull << 24);
}

int Crowd::add_kind(const CrowdKind &k) {
	kinds_.push_back(k);
	if (k.civilian) civilian_kinds_++;
	return int(kinds_.size()) - 1;
}

void Crowd::set_targets(const std::vector<CrowdTarget> &t) {
	targets_ = t;
	target_lookup_.clear();
	target_lookup_.reserve(t.size());
	for (size_t i = 0; i < t.size(); i++) {
		target_lookup_.push_back({t[i].handle, int(i)});
	}
	std::sort(target_lookup_.begin(), target_lookup_.end());
}

int Crowd::target_index(int64_t handle) const {
	if (handle == 0) {
		return -1;
	}
	auto it = std::lower_bound(target_lookup_.begin(), target_lookup_.end(), std::make_pair(handle, -1));
	if (it != target_lookup_.end() && it->first == handle) {
		return it->second;
	}
	return -1;
}

uint32_t Crowd::spawn(int kind, Vec2 pos, float hp, float damage, float rate, bool frenzied) {
	if (kind < 0 || kind >= int(kinds_.size()) || n_ >= INDEX_MASK) {
		return INVALID;
	}
	uint32_t index;
	if (!free_ids_.empty()) {
		index = free_ids_.back();
		free_ids_.pop_back();
	} else {
		if (slot_of_.size() >= INDEX_MASK) {
			return INVALID;  // every index is in use or retired
		}
		index = uint32_t(slot_of_.size());
		slot_of_.push_back(INVALID);
		gen_.push_back(0);
	}
	const uint32_t id = (uint32_t(gen_[index]) << INDEX_BITS) | index;
	const size_t s = n_++;
	auto grow = [&](auto &v) { if (v.size() < n_) v.resize(n_ * 2); };
	grow(px_); grow(py_); grow(hx_); grow(hy_); grow(hp_); grow(max_hp_); grow(dmg_); grow(rate_);
	grow(cd_); grow(slow_); grow(retarget_); grow(kind_); grow(frenzied_); grow(target_); grow(id_); grow(prey_); grow(flee_x_); grow(flee_y_);
	px_[s] = pos.x;
	py_[s] = pos.y;
	hx_[s] = -1.0f;
	hy_[s] = 0.0f;
	hp_[s] = hp;
	max_hp_[s] = hp;
	dmg_[s] = damage;
	rate_[s] = rate;
	cd_[s] = rand01() * 0.5f;
	slow_[s] = 0.0f;
	retarget_[s] = 0.0f;
	kind_[s] = uint16_t(kind);
	frenzied_[s] = frenzied ? 1 : 0;
	target_[s] = 0;
	prey_[s] = INVALID;
	flee_x_[s] = 0.0f;
	flee_y_[s] = 0.0f;
	id_[s] = id;
	slot_of_[index] = uint32_t(s);
	hash_dirty_ = true;
	return id;
}

// A slot whose generation would wrap back to 0 is retired instead of reused, so an
// id, once dead, can never name a live agent again (with 12 generation bits a
// reused slot would otherwise repeat its ids after 4096 reuses). Retiring costs
// one index per 4096 reuses of that slot: 2^20 slots x 4096 reuses is over four
// billion spawns before spawn() runs out of indices.
void Crowd::release_index(uint32_t index) {
	slot_of_[index] = INVALID;
	gen_[index] = uint16_t(gen_[index] + 1) & 0x0fff;
	if (gen_[index] != 0) {
		free_ids_.push_back(index);
	}
}

void Crowd::clear() {
	for (size_t i = 0; i < n_; i++) {
		const uint32_t index = id_[i] & INDEX_MASK;
		release_index(index);
	}
	n_ = 0;
	needs_compact_ = false;
	hash_dirty_ = true;
}

void Crowd::kill(size_t i) {
	const CrowdKind &k = kinds_[kind_[i]];
	deaths_.push_back({id_[i], kind_[i], {px_[i], py_[i]}, k.radius * grid_.tile()});
	needs_compact_ = true;
}

void Crowd::compact() {
	size_t i = 0;
	while (i < n_) {
		if (hp_[i] > 0.0f) {
			i++;
			continue;
		}
		const uint32_t index = id_[i] & INDEX_MASK;
		release_index(index);
		const size_t last = --n_;
		if (i != last) {
			px_[i] = px_[last]; py_[i] = py_[last]; hx_[i] = hx_[last]; hy_[i] = hy_[last];
			hp_[i] = hp_[last]; max_hp_[i] = max_hp_[last]; dmg_[i] = dmg_[last]; rate_[i] = rate_[last];
			cd_[i] = cd_[last]; slow_[i] = slow_[last]; retarget_[i] = retarget_[last];
			kind_[i] = kind_[last]; frenzied_[i] = frenzied_[last]; target_[i] = target_[last]; id_[i] = id_[last];
			prey_[i] = prey_[last]; flee_x_[i] = flee_x_[last]; flee_y_[i] = flee_y_[last];
			slot_of_[id_[i] & INDEX_MASK] = uint32_t(i);
		}
	}
	needs_compact_ = false;
	hash_dirty_ = true;
}

bool Crowd::alive(uint32_t id) const {
	const uint32_t index = id & INDEX_MASK;
	if (id == INVALID || index >= slot_of_.size() || slot_of_[index] == INVALID) {
		return false;
	}
	const uint32_t s = slot_of_[index];
	return id_[s] == id && hp_[s] > 0.0f;
}

Vec2 Crowd::position(uint32_t id) const {
	if (!alive(id)) {
		return {};
	}
	const uint32_t s = slot_of_[id & INDEX_MASK];
	return {px_[s], py_[s]};
}

int Crowd::kind_of(uint32_t id) const {
	return alive(id) ? int(kind_[slot_of_[id & INDEX_MASK]]) : -1;
}

float Crowd::radius_px(uint32_t id) const {
	if (!alive(id)) {
		return 0.0f;
	}
	return kinds_[kind_[slot_of_[id & INDEX_MASK]]].radius * grid_.tile();
}

void Crowd::build_shelter_field(const GridField &src, const std::vector<int32_t> &shelters, GridField &dst) {
	if (shelters.empty()) {
		dst = GridField();  // no civilians' field: free it (big maps)
		return;
	}
	const int w = src.width(), h = src.height();
	if (dst.width() != w || dst.height() != h || dst.tile() != src.tile()) dst.resize(w, h, src.tile());
	dst.set_diagonals(src.diagonals());
	for (int y = 0; y < h; y++) {
		for (int x = 0; x < w; x++) dst.set_blocked_cell(y * w + x, src.solid(x, y));
	}
	std::vector<int32_t> goal;
	goal.reserve(shelters.size());
	for (int32_t c : shelters) {
		if (c >= 0 && int64_t(c) < int64_t(w) * h) goal.push_back(c);
	}
	dst.set_goal(goal);
	dst.update();  // a broken wall only opens cells: repaired locally
}

void Crowd::rebuild_shelters() {
	finish_fields();
	build_shelter_field(grid_, shelters_, safe_);
}

void Crowd::rebuild_fields_later(int delay_steps) {
	finish_fields();
	grid_.hand_off(job_grid_);
	job_safe_ = safe_;
	job_shelters_ = shelters_;
	auto work = [this] { job_grid_.update(); build_shelter_field(job_grid_, job_shelters_, job_safe_); };
	if (background_) {
		job_wait_ = background_(work);
	} else {
		work();
	}
	swap_at_ = int64_t(step_count_) + std::max(1, delay_steps);
}

void Crowd::finish_fields() {
	if (swap_at_ < 0) return;
	if (job_wait_) {
		job_wait_();
		job_wait_ = nullptr;
	}
	grid_.adopt(job_grid_);
	std::swap(safe_, job_safe_);
	job_grid_ = GridField();
	job_safe_ = GridField();
	swap_at_ = -1;
}

Crowd::~Crowd() {
	if (job_wait_) job_wait_();
}

// ------------------------------------------------------------------ hashing

void Crowd::build_hash() {
	const float t = grid_.tile();
	hw_ = std::max(1, grid_.width());
	hh_ = std::max(1, grid_.height());
	const size_t cells = size_t(hw_) * hh_;
	if (cell_of_.size() < n_) {
		cell_of_.resize(n_);
		sorted_.resize(n_);
		bucket_of_.resize(n_);
	}
	const float inv = 1.0f / t;
	for (size_t i = 0; i < n_; i++) {
		int cx = std::clamp(int(px_[i] * inv), 0, hw_ - 1);
		int cy = std::clamp(int(py_[i] * inv), 0, hh_ - 1);
		cell_of_[i] = uint32_t(cy * hw_ + cx);
	}
	// Small maps: one bucket per cell. Big maps with few agents per cell: an
	// open-addressed table of the occupied cells, so a step costs O(agents),
	// not O(cells). Each cell holds its agents in slot order either way, so
	// every query and the separation see exactly the same sequence.
	sparse_ = hash_mode_ == 2 || (hash_mode_ == 0 && cells > 65536 && cells > 8 * n_);
	size_t buckets = cells;
	if (sparse_) {
		buckets = 64;
		table_bits_ = 6;
		while (buckets < 2 * n_) { buckets <<= 1; table_bits_++; }
		table_key_.assign(buckets, -1);
		for (size_t i = 0; i < n_; i++) {
			const int32_t c = int32_t(cell_of_[i]);
			uint32_t h = table_hash(c);
			while (table_key_[h] >= 0 && table_key_[h] != c) h = (h + 1) & uint32_t(buckets - 1);
			table_key_[h] = c;
			bucket_of_[i] = h;
		}
	} else {
		for (size_t i = 0; i < n_; i++) bucket_of_[i] = cell_of_[i];
	}
	cell_start_.assign(buckets + 1, 0);
	for (size_t i = 0; i < n_; i++) cell_start_[bucket_of_[i] + 1]++;
	for (size_t c = 0; c < buckets; c++) cell_start_[c + 1] += cell_start_[c];
	// Stable fill using a running cursor per bucket.
	std::vector<uint32_t> &cursor = scratch_;
	cursor.assign(cell_start_.begin(), cell_start_.end() - 1);
	for (size_t i = 0; i < n_; i++) sorted_[cursor[bucket_of_[i]]++] = uint32_t(i);
	hash_dirty_ = false;
}

Crowd::Range Crowd::cell_range(int c) const {
	if (!sparse_) return {cell_start_[c], cell_start_[c + 1]};
	const uint32_t mask = (1u << table_bits_) - 1;
	for (uint32_t h = table_hash(c);; h = (h + 1) & mask) {
		const int32_t k = table_key_[h];
		if (k == c) return {cell_start_[h], cell_start_[h + 1]};
		if (k < 0) return {0, 0};
	}
}

template <typename F>
static inline void for_cells(int hw, int hh, float tile, Vec2 p, float r, F &&f) {
	const float inv = 1.0f / tile;
	const int x0 = std::max(0, int(std::floor((p.x - r) * inv)));
	const int y0 = std::max(0, int(std::floor((p.y - r) * inv)));
	const int x1 = std::min(hw - 1, int(std::floor((p.x + r) * inv)));
	const int y1 = std::min(hh - 1, int(std::floor((p.y + r) * inv)));
	for (int y = y0; y <= y1; y++) {
		for (int x = x0; x <= x1; x++) {
			f(y * hw + x);
		}
	}
}

uint32_t Crowd::nearest(Vec2 p, float r) {
	ensure_hash();
	float best = r * r;
	uint32_t out = INVALID;
	for_cells(hw_, hh_, grid_.tile(), p, r, [&](int c) {
		const Range rg = cell_range(c);
		for (uint32_t k = rg.begin; k < rg.end; k++) {
			const uint32_t i = sorted_[k];
			if (skip(i)) continue;
			const float dx = px_[i] - p.x, dy = py_[i] - p.y;
			const float d = dx * dx + dy * dy;
			// Ties broken by id so results don't depend on slot order.
			if (d < best || (d == best && out != INVALID && id_[i] < out)) {
				best = d;
				out = id_[i];
			}
		}
	});
	return out;
}

void Crowd::query_radius(Vec2 p, float r, std::vector<uint32_t> &out) {
	ensure_hash();
	out.clear();
	const float r2 = r * r;
	for_cells(hw_, hh_, grid_.tile(), p, r, [&](int c) {
		const Range rg = cell_range(c);
		for (uint32_t k = rg.begin; k < rg.end; k++) {
			const uint32_t i = sorted_[k];
			if (skip(i)) continue;
			const float dx = px_[i] - p.x, dy = py_[i] - p.y;
			if (dx * dx + dy * dy <= r2) out.push_back(id_[i]);
		}
	});
}

void Crowd::query_segment(Vec2 a, Vec2 b, float extra, int max_hits, std::vector<SegmentHit> &out) {
	ensure_hash();
	out.clear();
	float max_r = 0.0f;
	for (const CrowdKind &k : kinds_) max_r = std::max(max_r, k.radius);
	const float t = grid_.tile();
	const Vec2 mid = (a + b) * 0.5f;
	const float half = std::sqrt((b - a).length_sq()) * 0.5f + max_r * t + extra;
	const Vec2 ab = b - a;
	const float ab2 = ab.length_sq();
	std::vector<std::pair<float, uint32_t>> hits;
	for_cells(hw_, hh_, t, mid, half, [&](int c) {
		const Range rg = cell_range(c);
		for (uint32_t k = rg.begin; k < rg.end; k++) {
			const uint32_t i = sorted_[k];
			if (skip(i)) continue;
			const Vec2 p(px_[i], py_[i]);
			float u = ab2 > 0.0f ? clampf((p - a).dot(ab) / ab2, 0.0f, 1.0f) : 0.0f;
			const Vec2 cp = a + ab * u;
			const float reach = kinds_[kind_[i]].radius * t + extra;
			if ((p - cp).length_sq() <= reach * reach) {
				hits.push_back({(p - a).length_sq(), i});
			}
		}
	});
	std::sort(hits.begin(), hits.end(), [&](auto &x, auto &y) {
		return x.first < y.first || (x.first == y.first && id_[x.second] < id_[y.second]);
	});
	const size_t m = max_hits < 0 ? hits.size() : std::min(hits.size(), size_t(max_hits));
	for (size_t k = 0; k < m; k++) {
		const uint32_t i = hits[k].second;
		out.push_back({id_[i], {px_[i], py_[i]}});
	}
}

// ------------------------------------------------------------------ effects

void Crowd::damage(uint32_t id, float amount) {
	if (!alive(id)) return;
	const uint32_t s = slot_of_[id & INDEX_MASK];
	hp_[s] -= amount;
	if (hp_[s] <= 0.0f) kill(s);
}

int Crowd::damage_radius(Vec2 p, float r, float amount) {
	std::vector<uint32_t> ids;
	query_radius(p, r, ids);
	for (uint32_t id : ids) damage(id, amount);
	return int(ids.size());
}

void Crowd::push_radius(Vec2 p, float r, float dist) {
	std::vector<uint32_t> ids;
	query_radius(p, r, ids);
	for (uint32_t id : ids) {
		const uint32_t s = slot_of_[id & INDEX_MASK];
		const Vec2 d = normalized(Vec2(px_[s], py_[s]) - p);
		const Vec2 np(px_[s] + d.x * dist, py_[s] + d.y * dist);
		if (!grid_.solid_at(np)) {
			px_[s] = np.x;
			py_[s] = np.y;
		}
	}
	hash_dirty_ = true;
}

void Crowd::slow_radius(Vec2 p, float r, float seconds) {
	std::vector<uint32_t> ids;
	query_radius(p, r, ids);
	for (uint32_t id : ids) {
		const uint32_t s = slot_of_[id & INDEX_MASK];
		slow_[s] = std::max(slow_[s], seconds);
	}
}

// ------------------------------------------------------------------ simulation

int Crowd::advance(float delta) {
	accum_ += std::max(0.0f, delta);
	int steps = 0;
	while (accum_ >= FIXED_DT && steps < max_steps_) {
		step(FIXED_DT);
		accum_ -= FIXED_DT;
		steps++;
	}
	if (accum_ >= FIXED_DT) {
		dropped_ += accum_;
		accum_ = 0.0f;
	}
	return steps;
}

int64_t Crowd::pick_target(size_t i) {
	const CrowdKind &k = kinds_[kind_[i]];
	const float t = grid_.tile();
	const Vec2 p(px_[i], py_[i]);
	auto nearest_of = [&](TargetKind kind, float r, bool use_center) -> int {
		float best = r * r;
		int out = -1;
		for (size_t j = 0; j < targets_.size(); j++) {
			const CrowdTarget &tg = targets_[j];
			if (tg.kind != kind) continue;
			const Vec2 c = use_center ? tg.center() : tg.rect_pos;
			const float d = (c - p).length_sq();
			if (d < best) {
				best = d;
				out = int(j);
			}
		}
		return out;
	};
	// Civilians: script ones and, when the crowd has a civilian kind, civilian
	// agents; the nearer wins (a script civilian on a tie).
	prey_[i] = INVALID;
	auto civilian_within = [&](float r) -> int {
		const int js = nearest_of(TARGET_CIVILIAN, r, false);
		if (civilian_kinds_ == 0) return js;
		const uint32_t s = nearest_civilian(p, r);
		if (s == INVALID) return js;
		if (js >= 0 && (targets_[js].rect_pos - p).length_sq() <= (Vec2(snap_x_[s], snap_y_[s]) - p).length_sq()) return js;
		prey_[i] = id_[s];
		return -1;
	};
	int j = -1;
	if (k.hunt_civilians > 0.0f) {
		j = civilian_within(k.hunt_civilians * t);
		if (prey_[i] != INVALID) return 0;
	}
	if (j < 0) j = nearest_of(TARGET_SOLDIER, (k.range > 0.0f ? k.aggro_ranged : k.aggro_melee) * t, false);
	if (j < 0) {
		j = civilian_within(k.civ_seek * t);
		if (prey_[i] != INVALID) return 0;
	}
	if (j < 0 && k.struct_seek > 0.0f) j = nearest_of(TARGET_STRUCTURE, k.struct_seek * t, true);
	return j < 0 ? 0 : targets_[j].handle;
}

uint32_t Crowd::nearest_civilian(Vec2 p, float r) const {
	if (civ_live_ == 0) return INVALID;  // no civilian agents: skip scanning every hostile in range
	float best = r * r;
	uint32_t out = INVALID;
	for_cells(hw_, hh_, grid_.tile(), p, r, [&](int c) {
		const Range rg = cell_range(c);
		for (uint32_t k = rg.begin; k < rg.end; k++) {
			if (hrole_[k] != 2) continue;
			const float dx = hsnap_x_[k] - p.x, dy = hsnap_y_[k] - p.y;
			const float d = dx * dx + dy * dy;
			const uint32_t o = sorted_[k];
			if (d < best || (d == best && out != INVALID && id_[o] < id_[out])) {
				best = d;
				out = o;
			}
		}
	});
	return out;
}

bool Crowd::chase_civilian(size_t i, float dt, float speed, std::vector<AttackEvent> &out) {
	const uint32_t id = prey_[i];
	const uint32_t index = id & INDEX_MASK;
	if (index >= slot_of_.size() || slot_of_[index] == INVALID) return false;
	const uint32_t s = slot_of_[index];
	if (id_[s] != id || hp_[s] <= 0.0f) return false;
	const CrowdKind &k = kinds_[kind_[i]];
	const float t = grid_.tile();
	const Vec2 p(px_[i], py_[i]);
	const Vec2 tp(snap_x_[s], snap_y_[s]);
	const float d = std::sqrt((tp - p).length_sq());
	const float reach = k.range * t;
	const float attack_r = reach > 0.0f ? reach : k.radius * t + 10.0f + kinds_[kind_[s]].radius * t;
	if (d <= attack_r) {
		if (cd_[i] <= 0.0f && !frozen_) {
			cd_[i] = rate_[i];
			out.push_back({id_[i], kind_[i], int64_t(id), dmg_[i], reach > 0.0f, p, tp, true});
		}
		const Vec2 h = normalized(tp - p);
		if (h.length_sq() > 0.0f) { hx_[i] = h.x; hy_[i] = h.y; }
		return true;
	}
	move(i, normalized(tp - p), speed * dt);
	return true;
}

void Crowd::move(size_t i, Vec2 dir, float dist) {
	const Vec2 p(px_[i], py_[i]);
	const Vec2 np = p + dir * dist;
	if (!grid_.solid_at(np)) {
		px_[i] = np.x;
		py_[i] = np.y;
	} else if (!grid_.solid_at({np.x, p.y})) {
		px_[i] = np.x;
	} else if (!grid_.solid_at({p.x, np.y})) {
		py_[i] = np.y;
	}
	hx_[i] = dir.x;
	hy_[i] = dir.y;
}

float Crowd::agent_rand(size_t i, uint32_t salt) const {
	// Stateless per-agent random: same value whatever thread runs the agent.
	uint64_t h = rng_ ^ (uint64_t(id_[i]) * 0x9e3779b97f4a7c15ull) ^ (step_count_ * 0xbf58476d1ce4e5b9ull) ^ (uint64_t(salt) << 56);
	h ^= h >> 30; h *= 0xbf58476d1ce4e5b9ull;
	h ^= h >> 27; h *= 0x94d049bb133111ebull;
	h ^= h >> 31;
	return float(h >> 40) / float(1ull << 24);
}

void Crowd::run_chunks(const std::function<void(size_t, size_t, int)> &fn) {
	auto chunk = [&](int c) {
		const size_t b = n_ * size_t(c) / CHUNKS, e = n_ * size_t(c + 1) / CHUNKS;
		fn(b, e, c);
	};
	if (parallel_ && n_ >= PARALLEL_MIN) {
		parallel_(CHUNKS, chunk);
	} else {
		for (int c = 0; c < CHUNKS; c++) chunk(c);
	}
}

void Crowd::step(float dt) {
	if (swap_at_ >= 0 && int64_t(step_count_) >= swap_at_) finish_fields();
	if (needs_compact_) compact();
	const bool civ = civilian_kinds_ > 0;
	if (civ) {
		// Agents look at each other this step: give them the hash and the
		// positions from before anyone moved, whatever order chunks run in.
		ensure_hash();
		snap_x_.assign(px_.begin(), px_.begin() + n_);
		snap_y_.assign(py_.begin(), py_.begin() + n_);
		hsnap_x_.resize(n_);
		hsnap_y_.resize(n_);
		hrole_.resize(n_);
		civ_live_ = 0;
		for (size_t k = 0; k < n_; k++) {
			const uint32_t o = sorted_[k];
			hsnap_x_[k] = px_[o];
			hsnap_y_[k] = py_[o];
			hrole_[k] = hp_[o] <= 0.0f ? 0 : (kinds_[kind_[o]].civilian ? 2 : 1);
			civ_live_ += hrole_[k] == 2;
		}
	}
	run_chunks([&](size_t b, size_t e, int c) {
		std::vector<AttackEvent> &out = chunk_attacks_[c];
		out.clear();
		chunk_saved_[c].clear();
		for (size_t i = b; i < e; i++) {
			if (civ && kinds_[kind_[i]].civilian) {
				step_civilian(i, dt, chunk_saved_[c]);
			} else {
				step_agent(i, dt, out);
			}
		}
	});
	const size_t first = attacks_.size();
	for (int c = 0; c < CHUNKS; c++) {
		attacks_.insert(attacks_.end(), chunk_attacks_[c].begin(), chunk_attacks_[c].end());
	}
	if (civ) {
		// In merge order: hits on civilian agents, then arrivals at shelters.
		for (size_t a = first; a < attacks_.size(); a++) {
			if (attacks_[a].on_agent) damage(uint32_t(attacks_[a].target), attacks_[a].damage);
		}
		for (int c = 0; c < CHUNKS; c++) {
			for (uint32_t id : chunk_saved_[c]) {
				if (!alive(id)) continue;
				const uint32_t s = slot_of_[id & INDEX_MASK];
				saved_.push_back({id, kind_[s], {px_[s], py_[s]}});
				hp_[s] = 0.0f;
				needs_compact_ = true;
			}
		}
	}
	separate();
	step_count_++;
}

void Crowd::step_agent(size_t i, float dt, std::vector<AttackEvent> &out) {
	const float t = grid_.tile();
	const Vec2 goal_c = goal_pos_ + goal_size_ * 0.5f;
	if (hp_[i] <= 0.0f) return;
	const CrowdKind &k = kinds_[kind_[i]];
	cd_[i] = std::max(0.0f, cd_[i] - dt);
	slow_[i] = std::max(0.0f, slow_[i] - dt);
	const float speed = k.speed * t * (slow_[i] > 0.0f ? 0.5f : 1.0f);
	apply_push_zones(i, dt);
	const Vec2 p(px_[i], py_[i]);

	retarget_[i] -= dt;
	if (retarget_[i] <= 0.0f) {
		retarget_[i] = 0.3f + agent_rand(i, 1) * 0.2f;
		target_[i] = pick_target(i);
	}
	if (prey_[i] != INVALID) {
		if (chase_civilian(i, dt, speed, out)) return;
		prey_[i] = INVALID;
	}
	const float reach = k.range * t;
	const float melee_r = k.radius * t + 10.0f;
	const int ti = target_index(target_[i]);
	if (ti >= 0) {
		const CrowdTarget &tg = targets_[ti];
		const Vec2 tp = tg.closest_point(p);
		const float d = std::sqrt((tp - p).length_sq());
		const float attack_r = reach > 0.0f ? reach : melee_r + tg.radius;
		if (d <= attack_r) {
			if (cd_[i] <= 0.0f && !frozen_) {
				cd_[i] = rate_[i];
				out.push_back({id_[i], kind_[i], tg.handle, dmg_[i], reach > 0.0f, p, tp});
			}
			const Vec2 h = normalized(tp - p);
			if (h.length_sq() > 0.0f) { hx_[i] = h.x; hy_[i] = h.y; }
			return;
		}
		Vec2 dir = normalized(tp - p);
		// Follow the flow field when the straight line is blocked, or toward walls.
		if (grid_.solid_at(p + dir * (t * 0.6f)) || tg.kind == TARGET_STRUCTURE) {
			const int ci = grid_.cell_index_of(p);
			if (ci >= 0) dir = normalized(grid_.center_of(grid_.next(ci)) - p);
		}
		move(i, dir, speed * dt);
		return;
	}
	target_[i] = 0;
	if (rect_has(goal_pos_, goal_size_, p, melee_r)) {
		if (recycle_) {
			const Vec2 rp(recycle_pos_.x + agent_rand(i, 2) * recycle_size_.x, recycle_pos_.y + agent_rand(i, 3) * recycle_size_.y);
			if (!grid_.solid_at(rp)) { px_[i] = rp.x; py_[i] = rp.y; }
		} else if (cd_[i] <= 0.0f && !frozen_) {
			cd_[i] = rate_[i];
			out.push_back({id_[i], kind_[i], 0, dmg_[i], false, p, goal_c});
		}
		return;
	}
	const int ci = grid_.cell_index_of(p);
	Vec2 dir;
	if (ci < 0) {
		dir = normalized(goal_c - p);
	} else {
		const int nx = grid_.next(ci);
		const int64_t wall = grid_.wall_at(nx);
		if (wall != 0) {
			target_[i] = wall;  // break through
			return;
		}
		dir = normalized((nx != ci ? grid_.center_of(nx) : goal_c) - p);
	}
	move(i, dir, speed * dt);
}

void Crowd::apply_push_zones(size_t i, float dt) {
	const float t = grid_.tile();
	Vec2 p(px_[i], py_[i]);
	for (size_t z = 0; z + 2 < push_zones_.size(); z += 3) {
		const Vec2 zc(push_zones_[z], push_zones_[z + 1]);
		const float r = push_zones_[z + 2];
		if ((p - zc).length_sq() < r * r) {
			p = p + normalized(p - zc) * (t * 2.0f * dt);
		}
	}
	px_[i] = p.x;
	py_[i] = p.y;
}

void Crowd::step_civilian(size_t i, float dt, std::vector<uint32_t> &saved) {
	if (hp_[i] <= 0.0f) return;
	const CrowdKind &k = kinds_[kind_[i]];
	const float t = grid_.tile();
	cd_[i] = std::max(0.0f, cd_[i] - dt);
	slow_[i] = std::max(0.0f, slow_[i] - dt);
	apply_push_zones(i, dt);
	const Vec2 p(px_[i], py_[i]);

	const int ci = safe_.width() == grid_.width() && safe_.height() == grid_.height() ? safe_.cell_index_of(p) : -1;
	if (ci >= 0 && safe_.distance(ci) == 0) {
		saved.push_back(id_[i]);
		return;
	}
	Vec2 dir;
	if (ci >= 0 && safe_.distance(ci) < GridField::UNREACHABLE && safe_.next(ci) != ci) {
		dir = normalized(safe_.center_of(safe_.next(ci)) - p);
	}

	// Run from hostiles in reach, the nearest pushing hardest. Rescanned a few
	// times a second, like hostiles retargeting.
	retarget_[i] -= dt;
	const float r = k.flee_radius * t;
	if (retarget_[i] <= 0.0f && r > 0.0f) {
		retarget_[i] = 0.1f + agent_rand(i, 4) * 0.05f;
		Vec2 away;
		bool threat = false;
		for_cells(hw_, hh_, t, p, r, [&](int c) {
			const Range rg = cell_range(c);
			for (uint32_t q = rg.begin; q < rg.end; q++) {
				if (hrole_[q] != 1) continue;   // hostiles only (never this civilian itself)
				const float dx = p.x - hsnap_x_[q], dy = p.y - hsnap_y_[q];
				const float d2 = dx * dx + dy * dy;
				if (d2 > r * r) continue;
				const float d = std::sqrt(d2);
				threat = true;
				if (d < 0.01f) continue;
				const float w = (r - d) / (r * d);
				away = away + Vec2(dx * w, dy * w);
			}
		});
		Vec2 a = normalized(away);
		if (threat && a.length_sq() == 0.0f) a = Vec2(hx_[i] == 0.0f && hy_[i] == 0.0f ? 1.0f : -hx_[i], -hy_[i]);
		flee_x_[i] = threat ? a.x : 0.0f;
		flee_y_[i] = threat ? a.y : 0.0f;
	}
	float speed = k.speed * t * (slow_[i] > 0.0f ? 0.5f : 1.0f);
	if (flee_x_[i] != 0.0f || flee_y_[i] != 0.0f) {
		speed *= k.flee_speed;
		const Vec2 a(flee_x_[i], flee_y_[i]);
		// Toward shelter where that is not toward the threat; straight away otherwise.
		const Vec2 mix = normalized(dir + a * 1.5f);
		dir = mix.length_sq() > 0.0f ? mix : a;
	}
	if (dir.length_sq() == 0.0f) return;
	move(i, dir, speed * dt);
}

void Crowd::separate() {
	build_hash();
	const float t = grid_.tile();
	if (push_x_.size() < n_) {
		push_x_.resize(n_);
		push_y_.resize(n_);
	}
	if (sep_x_.size() < n_) {
		sep_x_.resize(n_);
		sep_y_.resize(n_);
		sep_r_.resize(n_);
	}
	for (size_t k = 0; k < n_; k++) {
		const uint32_t o = sorted_[k];
		sep_x_[k] = px_[o];
		sep_y_[k] = py_[o];
		sep_r_[k] = kinds_[kind_[o]].radius;
	}
	// At most SEP_NEIGHBOURS overlapping neighbours push each agent, met in the same fixed order:
	// a crowd spawned on one spot would otherwise cost (agents)^2 in its first steps. Agents
	// spread out with room to spare never have that many overlaps (the cap is a no-op for them).
	constexpr int SEP_NEIGHBOURS = 32;
	// Agents are visited in hash order, so neighbours share the cells just read; each agent's push
	// depends only on its own neighbours, met in the same cell and slot order as ever, so every
	// sum is added up in the same order and the result is bit-identical.
	run_chunks([&](size_t b, size_t e, int) {
	for (size_t si = b; si < e; si++) {
		const uint32_t i = sorted_[si];
		float pxi = 0.0f, pyi = 0.0f;
		int met = 0;
		const float ri = sep_r_[si];
		const float x = sep_x_[si], y = sep_y_[si];
		const int c = int(cell_of_[i]);
		const int cx = c % hw_, cy = c / hw_;
		const int x0 = std::max(0, cx - 1), x1 = std::min(hw_ - 1, cx + 1);
		for (int yy = std::max(0, cy - 1); yy <= std::min(hh_ - 1, cy + 1); yy++) {
			// dense hash: a row's cells are adjacent in sorted_, so the row is one range
			const int rows = sparse_ ? x1 - x0 + 1 : 1;
			for (int q = 0; q < rows; q++) {
				Range rg;
				if (sparse_) {
					rg = cell_range(yy * hw_ + x0 + q);
				} else {
					rg = {cell_start_[size_t(yy * hw_ + x0)], cell_start_[size_t(yy * hw_ + x1 + 1)]};
				}
				for (uint32_t k = rg.begin; k < rg.end; k++) {
					if (k == si) continue;
					const float min_d = (ri + sep_r_[k]) * t * 0.8f;
					float dx = x - sep_x_[k], dy = y - sep_y_[k];
					const float l2 = dx * dx + dy * dy;
					if (l2 >= min_d * min_d) continue;
					float l = std::sqrt(l2);
					if (l < 0.01f) {
						// Exactly stacked: split along a direction fixed by the id pair.
						const uint32_t o = sorted_[k];
						const uint32_t h = (id_[i] * 2654435761u) ^ (id_[o] * 40503u);
						// No sin/cos here: libm results differ between platforms, sqrt does not.
						float ux = float(int32_t(h & 0xffff) - 32768) + 0.5f;
						float uy = float(int32_t((h >> 16) & 0xffff) - 32768) + 0.5f;
						const float ul = std::sqrt(ux * ux + uy * uy);
						ux /= ul;
						uy /= ul;
						dx = ux * (id_[i] < id_[o] ? 1.0f : -1.0f);
						dy = uy * (id_[i] < id_[o] ? 1.0f : -1.0f);
						pxi += dx * min_d * 0.25f;
						pyi += dy * min_d * 0.25f;
					} else {
						const float s = (min_d - l) * 0.5f / l;
						pxi += dx * s;
						pyi += dy * s;
					}
					if (++met == SEP_NEIGHBOURS) goto pushed;
				}
			}
		}
	pushed:
		push_x_[i] = pxi;
		push_y_[i] = pyi;
	}
	});
	run_chunks([&](size_t b, size_t e, int) {
	for (size_t i = b; i < e; i++) {
		if (push_x_[i] == 0.0f && push_y_[i] == 0.0f) continue;
		const Vec2 np(px_[i] + push_x_[i], py_[i] + push_y_[i]);
		if (!grid_.solid_at(np)) {
			px_[i] = np.x;
			py_[i] = np.y;
		}
	}
	});
	hash_dirty_ = true;
}

uint64_t Crowd::checksum() const {
	uint64_t h = 1469598103934665603ull;
	auto mix = [&](const void *p, size_t len) {
		const uint8_t *b = static_cast<const uint8_t *>(p);
		for (size_t k = 0; k < len; k++) { h ^= b[k]; h *= 1099511628211ull; }
	};
	for (size_t i = 0; i < n_; i++) {
		mix(&px_[i], 4); mix(&py_[i], 4); mix(&hp_[i], 4); mix(&id_[i], 4);
	}
	return h;
}

} // namespace current
