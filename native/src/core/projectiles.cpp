#include "projectiles.h"

#include <algorithm>
#include <cmath>
#include <limits>

namespace current {

static bool finite(float v) { return std::isfinite(v); }

uint64_t Projectiles::spawn(const ProjectileDesc &d) {
	if (!d.pos.finite() || !d.vel.finite() || !finite(d.radius) || d.radius < 0.0f || !finite(d.life) || d.life < 0.0f ||
			!finite(d.damage) || !finite(d.gravity_scale) || !finite(d.drag) || d.drag < 0.0f || d.pierce < 0)
		return 0;
	if (id_.size() >= MAX_PROJECTILES) return 0;
	uint32_t slot;
	if (!free_slots_.empty()) {
		slot = free_slots_.back();
		free_slots_.pop_back();
	} else {
		slot = uint32_t(row_of_slot_.size());
		row_of_slot_.push_back(-1);
		gen_.push_back(0);
	}
	gen_[slot]++;  // starts at 1, so no id is 0
	const uint64_t id = (uint64_t(gen_[slot]) << 32) | slot;
	row_of_slot_[slot] = int32_t(id_.size());
	id_.push_back(id);
	pos_.push_back(d.pos);
	vel_.push_back(d.vel);
	radius_.push_back(d.radius);
	life_.push_back(d.life);
	damage_.push_back(d.damage);
	gravity_scale_.push_back(d.gravity_scale);
	drag_.push_back(d.drag);
	layers_.push_back(d.layers);
	owner_.push_back(d.owner);
	pierce_.push_back(d.pierce);
	tag_.push_back(d.tag);
	recent_.insert(recent_.end(), RECENT, 0);
	dead_.push_back(0);
	return id;
}

int Projectiles::find(uint64_t id) const {
	const uint32_t slot = uint32_t(id & 0xffffffffu);
	const uint32_t gen = uint32_t(id >> 32);
	if (slot >= row_of_slot_.size() || gen_[slot] != gen) return -1;
	const int r = row_of_slot_[slot];
	return (r >= 0 && !dead_[r]) ? r : -1;
}

bool Projectiles::alive(uint64_t id) const { return find(id) >= 0; }

bool Projectiles::get(uint64_t id, Vec3 &pos, Vec3 &vel) const {
	const int r = find(id);
	if (r < 0) return false;
	pos = pos_[r];
	vel = vel_[r];
	return true;
}

bool Projectiles::remove(uint64_t id) {
	const int r = find(id);
	if (r < 0) return false;
	dead_[r] = 1;
	compact();
	return true;
}

void Projectiles::clear() {
	for (size_t i = 0; i < id_.size(); i++) dead_[i] = 1;
	compact();
}

// Drops the dead rows, keeping the rest in order, and frees their slots. A slot whose
// generation is about to wrap is never reused, so an old id can never name a new shot.
void Projectiles::compact() {
	size_t w = 0;
	for (size_t i = 0; i < id_.size(); i++) {
		const uint32_t slot = uint32_t(id_[i] & 0xffffffffu);
		if (dead_[i]) {
			row_of_slot_[slot] = -1;
			if (gen_[slot] != 0xffffffffu) free_slots_.push_back(slot);
			continue;
		}
		if (w != i) {
			id_[w] = id_[i];
			pos_[w] = pos_[i];
			vel_[w] = vel_[i];
			radius_[w] = radius_[i];
			life_[w] = life_[i];
			damage_[w] = damage_[i];
			gravity_scale_[w] = gravity_scale_[i];
			drag_[w] = drag_[i];
			layers_[w] = layers_[i];
			owner_[w] = owner_[i];
			pierce_[w] = pierce_[i];
			tag_[w] = tag_[i];
			for (int k = 0; k < RECENT; k++) recent_[w * RECENT + k] = recent_[i * RECENT + k];
			dead_[w] = 0;
		}
		row_of_slot_[slot] = int32_t(w);
		w++;
	}
	id_.resize(w);
	pos_.resize(w);
	vel_.resize(w);
	radius_.resize(w);
	life_.resize(w);
	damage_.resize(w);
	gravity_scale_.resize(w);
	drag_.resize(w);
	layers_.resize(w);
	owner_.resize(w);
	pierce_.resize(w);
	tag_.resize(w);
	recent_.resize(w * RECENT);
	dead_.resize(w);
}

void Projectiles::step(float dt, const SpatialIndex *targets) {
	events_.clear();
	if (!finite(dt) || dt <= 0.0f) return;
	bool any_dead = false;
	for (size_t i = 0; i < id_.size(); i++) {
		const Vec3 p0 = pos_[i];
		Vec3 v = vel_[i] + gravity_ * (gravity_scale_[i] * dt);
		if (drag_[i] > 0.0f) v = v * std::max(0.0f, 1.0f - drag_[i] * dt);
		const Vec3 p1 = p0 + v * dt;
		life_[i] -= dt;
		// Flown out of float range (absurd speeds or gravity): it is gone, and says so.
		const bool lost = !p1.finite() || !v.finite() || std::fabs(p1.x) > 1.0e7f || std::fabs(p1.y) > 1.0e7f || std::fabs(p1.z) > 1.0e7f;
		auto emit = [&](ProjectileEventKind kind, int64_t target, const Vec3 &at, const Vec3 &n, bool stopped) {
			ProjectileEvent e;
			e.id = id_[i];
			e.kind = kind;
			e.target = target;
			e.tag = tag_[i];
			e.damage = damage_[i];
			e.point = at;
			e.normal = n;
			e.vel = v;
			e.stopped = stopped;
			events_.push_back(e);
		};
		if (lost) {
			emit(PROJECTILE_EXPIRED, 0, p0, Vec3(), true);
			dead_[i] = 1;
			any_dead = true;
			continue;
		}
		float tw = std::numeric_limits<float>::infinity();
		Vec3 wp, wn;
		if (world_ && (p1 - p0).length_sq() > 0.0f) {
			float t;
			if (world_(p0, p1, radius_[i], t, wp, wn) && t >= 0.0f && t <= 1.0f) tw = t;
		}
		bool stopped = false;
		if (targets && targets->size()) {
			ignore_.clear();
			if (owner_[i]) ignore_.push_back(owner_[i]);
			for (int k = 0; k < RECENT; k++)
				if (recent_[i * RECENT + k]) ignore_.push_back(recent_[i * RECENT + k]);
			targets->sweep(p0, p1, radius_[i], layers_[i], ignore_.data(), ignore_.size(), size_t(pierce_[i]) + 1, hits_);
			for (const SpatialHit &h : hits_) {
				if (h.t > tw) break;  // the wall is nearer
				int64_t *rec = &recent_[i * RECENT];
				for (int k = RECENT - 1; k > 0; k--) rec[k] = rec[k - 1];
				rec[0] = h.handle;
				if (pierce_[i] > 0) {
					pierce_[i]--;
					emit(PROJECTILE_HIT, h.handle, h.point, h.normal, false);
				} else {
					emit(PROJECTILE_HIT, h.handle, h.point, h.normal, true);
					pos_[i] = p0 + (p1 - p0) * h.t;
					stopped = true;
					break;
				}
			}
		}
		if (!stopped && tw <= 1.0f) {
			emit(PROJECTILE_WORLD, 0, wp, wn, true);
			pos_[i] = wp;
			stopped = true;
		}
		if (!stopped && life_[i] <= 0.0f) {
			emit(PROJECTILE_EXPIRED, 0, p1, Vec3(), true);
			stopped = true;
		}
		if (stopped) {
			dead_[i] = 1;
			any_dead = true;
		} else {
			pos_[i] = p1;
			vel_[i] = v;
		}
	}
	if (any_dead) compact();
}

} // namespace current
