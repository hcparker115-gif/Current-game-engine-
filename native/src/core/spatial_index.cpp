#include "spatial_index.h"

#include <algorithm>
#include <limits>

namespace current {

static float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

bool SpatialIndex::set_cell_size(float s) {
	if (!std::isfinite(s) || s <= 0.0f) return false;
	cell_ = s;
	dirty_ = true;
	return true;
}

bool SpatialIndex::set(int64_t handle, Vec3 pos, float radius, uint32_t layers) {
	if (handle == NONE || !pos.finite() || !std::isfinite(radius) || radius < 0.0f) return false;
	auto it = slot_.find(handle);
	if (it != slot_.end()) {
		const uint32_t i = it->second;
		pos_[i] = pos;
		radius_[i] = radius;
		layers_[i] = layers;
	} else {
		if (handle_.size() >= MAX_ITEMS) return false;
		slot_.emplace(handle, uint32_t(handle_.size()));
		handle_.push_back(handle);
		pos_.push_back(pos);
		radius_.push_back(radius);
		layers_.push_back(layers);
	}
	dirty_ = true;
	return true;
}

bool SpatialIndex::move(int64_t handle, Vec3 pos) {
	if (!pos.finite()) return false;
	auto it = slot_.find(handle);
	if (it == slot_.end()) return false;
	pos_[it->second] = pos;
	dirty_ = true;
	return true;
}

bool SpatialIndex::remove(int64_t handle) {
	auto it = slot_.find(handle);
	if (it == slot_.end()) return false;
	const uint32_t i = it->second;
	const uint32_t last = uint32_t(handle_.size() - 1);
	slot_.erase(it);
	if (i != last) {
		handle_[i] = handle_[last];
		pos_[i] = pos_[last];
		radius_[i] = radius_[last];
		layers_[i] = layers_[last];
		slot_[handle_[i]] = i;
	}
	handle_.pop_back();
	pos_.pop_back();
	radius_.pop_back();
	layers_.pop_back();
	dirty_ = true;
	return true;
}

void SpatialIndex::clear() {
	handle_.clear();
	pos_.clear();
	radius_.clear();
	layers_.clear();
	slot_.clear();
	dirty_ = true;
}

bool SpatialIndex::get(int64_t handle, Vec3 &pos, float &radius, uint32_t &layers) const {
	auto it = slot_.find(handle);
	if (it == slot_.end()) return false;
	pos = pos_[it->second];
	radius = radius_[it->second];
	layers = layers_[it->second];
	return true;
}

SpatialIndex::Key SpatialIndex::key_of(float x, float z) const {
	// Clamped, so a far-away item still lands in a cell (the edge one) instead of overflowing.
	const float lim = 1.0e9f;
	return {int32_t(std::floor(clampf(x / cell_, -lim, lim))), int32_t(std::floor(clampf(z / cell_, -lim, lim)))};
}

uint32_t SpatialIndex::bucket_of(Key k) const {
	return ((uint32_t(k.x) * 73856093u) ^ (uint32_t(k.z) * 19349663u)) & mask_;
}

void SpatialIndex::rebuild() const {
	if (!dirty_) return;
	const size_t n = handle_.size();
	uint32_t buckets = 16;
	while (buckets < n * 2) buckets <<= 1;
	mask_ = buckets - 1;
	start_.assign(buckets + 1, 0);
	key_.resize(n);
	max_radius_ = 0.0f;
	std::vector<uint32_t> bucket(n);
	for (size_t i = 0; i < n; i++) {
		key_[i] = key_of(pos_[i].x, pos_[i].z);
		bucket[i] = bucket_of(key_[i]);
		start_[bucket[i] + 1]++;
		max_radius_ = std::max(max_radius_, radius_[i]);
	}
	for (uint32_t b = 0; b < buckets; b++) start_[b + 1] += start_[b];
	order_.resize(n);
	std::vector<uint32_t> fill(start_.begin(), start_.end() - 1);
	for (size_t i = 0; i < n; i++) order_[fill[bucket[i]]++] = uint32_t(i);
	dirty_ = false;
	stats_.rebuilds++;
}

template <typename Fn>
void SpatialIndex::visit(float x0, float z0, float x1, float z1, Fn fn) const {
	rebuild();
	const size_t n = handle_.size();
	if (n == 0) return;
	const Key a = key_of(x0, z0);
	const Key b = key_of(x1, z1);
	const int64_t cells = (int64_t(b.x) - a.x + 1) * (int64_t(b.z) - a.z + 1);
	if (cells >= int64_t(n) || cells >= int64_t(mask_ + 1)) {
		stats_.visited += n;
		for (uint32_t i = 0; i < n; i++) fn(i);
		return;
	}
	for (int32_t cx = a.x; cx <= b.x; cx++) {
		for (int32_t cz = a.z; cz <= b.z; cz++) {
			const Key k{cx, cz};
			const uint32_t bk = bucket_of(k);
			for (uint32_t e = start_[bk]; e < start_[bk + 1]; e++) {
				const uint32_t i = order_[e];
				stats_.visited++;
				if (key_[i] == k) fn(i);
			}
		}
	}
}

void SpatialIndex::query_sphere(Vec3 c, float r, uint32_t layers, size_t max_results, std::vector<int64_t> &out) const {
	out.clear();
	if (!c.finite() || !(r >= 0.0f)) return;
	rebuild();
	const float w = r + max_radius_;
	std::vector<std::pair<float, int64_t>> found;
	visit(c.x - w, c.z - w, c.x + w, c.z + w, [&](uint32_t i) {
		if (!(layers_[i] & layers)) return;
		const float reach = r + radius_[i];
		const float d2 = (pos_[i] - c).length_sq();
		if (d2 <= reach * reach) found.push_back({std::max(0.0f, std::sqrt(d2) - radius_[i]), handle_[i]});
	});
	std::sort(found.begin(), found.end());
	if (max_results && found.size() > max_results) found.resize(max_results);
	for (auto &f : found) out.push_back(f.second);
}

void SpatialIndex::query_box(Vec3 lo, Vec3 hi, uint32_t layers, std::vector<int64_t> &out) const {
	out.clear();
	if (!lo.finite() || !hi.finite()) return;
	Vec3 a(std::min(lo.x, hi.x), std::min(lo.y, hi.y), std::min(lo.z, hi.z));
	Vec3 b(std::max(lo.x, hi.x), std::max(lo.y, hi.y), std::max(lo.z, hi.z));
	rebuild();
	const float w = max_radius_;
	visit(a.x - w, a.z - w, b.x + w, b.z + w, [&](uint32_t i) {
		if (!(layers_[i] & layers)) return;
		const Vec3 &p = pos_[i];
		const Vec3 q(clampf(p.x, a.x, b.x), clampf(p.y, a.y, b.y), clampf(p.z, a.z, b.z));
		if ((p - q).length_sq() <= radius_[i] * radius_[i]) out.push_back(handle_[i]);
	});
	std::sort(out.begin(), out.end());
}

void SpatialIndex::nearest(Vec3 c, size_t k, float max_distance, uint32_t layers, int64_t ignore, std::vector<int64_t> &out) const {
	out.clear();
	if (!c.finite() || k == 0 || std::isnan(max_distance) || max_distance < 0.0f) return;
	rebuild();
	if (handle_.empty()) return;
	// Grow the search until it holds k candidates or reaches max_distance: everything within
	// r of c has been seen, so the k nearest found are the k nearest there are.
	float r = cell_;
	std::vector<std::pair<float, int64_t>> found;
	for (;;) {
		const float lim = std::min(r, max_distance);
		found.clear();
		const float w = lim + max_radius_;
		visit(c.x - w, c.z - w, c.x + w, c.z + w, [&](uint32_t i) {
			if (!(layers_[i] & layers) || handle_[i] == ignore) return;
			const float d = std::max(0.0f, (pos_[i] - c).length() - radius_[i]);
			if (d <= lim) found.push_back({d, handle_[i]});
		});
		if (found.size() >= k || lim >= max_distance || w >= 1.0e9f) break;
		// Every item was visited (the box covered the grid): nothing further away exists.
		const Key a = key_of(c.x - w, c.z - w), b = key_of(c.x + w, c.z + w);
		if ((int64_t(b.x) - a.x + 1) * (int64_t(b.z) - a.z + 1) >= int64_t(handle_.size())) {
			found.clear();
			for (uint32_t i = 0; i < handle_.size(); i++) {
				if (!(layers_[i] & layers) || handle_[i] == ignore) continue;
				const float d = std::max(0.0f, (pos_[i] - c).length() - radius_[i]);
				if (d <= max_distance) found.push_back({d, handle_[i]});
			}
			break;
		}
		r *= 2.0f;
	}
	std::sort(found.begin(), found.end());
	if (found.size() > k) found.resize(k);
	for (auto &f : found) out.push_back(f.second);
}

void SpatialIndex::sweep(Vec3 from, Vec3 to, float radius, uint32_t layers, const int64_t *ignore, size_t n_ignore,
		size_t max_hits, std::vector<SpatialHit> &out) const {
	out.clear();
	if (!from.finite() || !to.finite() || !std::isfinite(radius) || radius < 0.0f) return;
	rebuild();
	const size_t n = handle_.size();
	if (n == 0) return;
	const Vec3 d = to - from;
	const float dd = d.length_sq();
	if (!std::isfinite(dd)) return;  // a segment too long for floats: no answer beats a wrong one
	auto test = [&](uint32_t i) {
		if (!(layers_[i] & layers)) return;
		for (size_t k = 0; k < n_ignore; k++)
			if (ignore[k] == handle_[i]) return;
		const float R = radius + radius_[i];
		const Vec3 m = from - pos_[i];
		const float c = m.length_sq() - R * R;
		float t;
		if (c <= 0.0f) {
			t = 0.0f;  // starts inside
		} else {
			if (dd <= 0.0f) return;
			const float b = m.dot(d);
			if (b >= 0.0f) return;  // moving away
			const float disc = b * b - dd * c;
			if (disc < 0.0f) return;
			t = (-b - std::sqrt(disc)) / dd;
			if (!(t >= 0.0f && t <= 1.0f)) return;  // also NaN, which would break the sort
		}
		SpatialHit h;
		h.handle = handle_[i];
		h.t = t;
		const Vec3 at = from + d * t;
		Vec3 nrm = at - pos_[i];
		const float l = nrm.length();
		if (l > 1e-6f) {
			nrm = nrm * (1.0f / l);
		} else if (dd > 0.0f) {
			nrm = d * (-1.0f / std::sqrt(dd));
		} else {
			nrm = Vec3(0, 1, 0);
		}
		h.normal = nrm;
		h.point = pos_[i] + nrm * radius_[i];
		out.push_back(h);
	};
	// The columns of cells the swept capsule crosses, each only over the rows it spans; one pass
	// over every item instead when that touches fewer entries.
	const float w = radius + max_radius_;
	const float x0 = std::min(from.x, to.x) - w, x1 = std::max(from.x, to.x) + w;
	const Key ka = key_of(x0, 0.0f), kb = key_of(x1, 0.0f);
	struct Span { int32_t cx; float z0, z1; };
	std::vector<Span> spans;
	int64_t cells = 0;
	if (int64_t(kb.x) - ka.x + 1 <= int64_t(n)) {
		for (int32_t cx = ka.x; cx <= kb.x && cells < int64_t(n); cx++) {
			const float cx0 = std::max(x0, cx * cell_) - w, cx1 = std::min(x1, (cx + 1) * cell_) + w;
			float t0 = 0.0f, t1 = 1.0f;
			if (std::fabs(d.x) > 1e-9f) {
				float ta = (cx0 - from.x) / d.x, tb = (cx1 - from.x) / d.x;
				if (ta > tb) std::swap(ta, tb);
				t0 = std::max(0.0f, ta);
				t1 = std::min(1.0f, tb);
				if (t0 > t1) continue;
			}
			const float za = from.z + d.z * t0, zb = from.z + d.z * t1;
			spans.push_back({cx, std::min(za, zb) - w, std::max(za, zb) + w});
			cells += int64_t(key_of(0.0f, spans.back().z1).z) - key_of(0.0f, spans.back().z0).z + 1;
		}
	} else {
		cells = int64_t(n);
	}
	if (cells >= int64_t(n)) {
		stats_.visited += n;
		for (uint32_t i = 0; i < n; i++) test(i);
	} else {
		for (const Span &sp : spans) {
			const float mid = (sp.cx + 0.5f) * cell_;
			visit(mid, sp.z0, mid, sp.z1, test);
		}
	}
	std::sort(out.begin(), out.end(), [](const SpatialHit &a, const SpatialHit &b) {
		return a.t < b.t || (a.t == b.t && a.handle < b.handle);
	});
	// One hit per item (a wide capsule can reach an item from two columns' visits; the same
	// item always gives the same t, so its copies sit together).
	out.erase(std::unique(out.begin(), out.end(), [](const SpatialHit &a, const SpatialHit &b) { return a.handle == b.handle; }), out.end());
	if (max_hits && out.size() > max_hits) out.resize(max_hits);
}

void SpatialIndex::pairs(float margin, uint32_t layers, std::vector<int64_t> &out) const {
	out.clear();
	if (!std::isfinite(margin)) return;
	rebuild();
	std::vector<std::pair<int64_t, int64_t>> found;
	for (uint32_t i = 0; i < handle_.size(); i++) {
		if (!(layers_[i] & layers)) continue;
		const Vec3 p = pos_[i];
		const float w = radius_[i] + max_radius_ + margin;
		visit(p.x - w, p.z - w, p.x + w, p.z + w, [&](uint32_t j) {
			if (j == i || !(layers_[j] & layers) || handle_[j] < handle_[i]) return;
			const float s = radius_[i] + radius_[j] + margin;
			if ((pos_[j] - p).length_sq() < s * s) found.push_back({handle_[i], handle_[j]});
		});
	}
	std::sort(found.begin(), found.end());
	out.reserve(found.size() * 2);
	for (auto &f : found) {
		out.push_back(f.first);
		out.push_back(f.second);
	}
}

void SpatialIndex::separation(const int64_t *handles, size_t n, uint32_t layers, bool planar, std::vector<Vec3> &out) const {
	out.assign(n, Vec3());
	rebuild();
	std::vector<std::pair<int64_t, Vec3>> pushes;
	for (size_t k = 0; k < n; k++) {
		auto it = slot_.find(handles[k]);
		if (it == slot_.end()) continue;
		const uint32_t i = it->second;
		const Vec3 p = pos_[i];
		const float w = radius_[i] + max_radius_;
		// Sum in handle order, so the float result does not depend on where items sit in the hash.
		pushes.clear();
		visit(p.x - w, p.z - w, p.x + w, p.z + w, [&](uint32_t j) {
			if (j == i || !(layers_[j] & layers)) return;
			Vec3 d = p - pos_[j];
			if (planar) d.y = 0.0f;
			const float s = radius_[i] + radius_[j];
			const float l2 = d.length_sq();
			if (s <= 0.0f || l2 >= s * s) return;
			const float l = std::sqrt(l2);
			Vec3 dir;
			if (l > 1e-6f) {
				dir = d * (1.0f / l);
			} else {
				dir = Vec3(handle_[i] < handle_[j] ? 1.0f : -1.0f, 0.0f, 0.0f);  // same spot: split along x
			}
			pushes.push_back({handle_[j], dir * ((s - l) / s)});
		});
		std::sort(pushes.begin(), pushes.end(), [](const std::pair<int64_t, Vec3> &a, const std::pair<int64_t, Vec3> &b) { return a.first < b.first; });
		Vec3 sum;
		for (auto &q : pushes) sum += q.second;
		out[k] = sum;
	}
}

} // namespace current
