// Unit tests for the engine-free spatial index and projectile cores. Every index query is
// checked against a brute-force answer over random scenes, at several cell sizes.
// Build: see SConstruct `tests` target, or
//   g++ -std=c++17 -O2 -ffp-contract=off -Isrc/core tests/test_spatial.cpp src/core/*.cpp
#include "projectiles.h"
#include "spatial_index.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <random>
#include <vector>

using namespace current;

static int failures = 0;
static int checks = 0;
#define CHECK(cond, msg)                                              \
	do {                                                              \
		checks++;                                                     \
		if (!(cond)) {                                                \
			failures++;                                               \
			std::printf("  FAIL %s:%d  %s\n", __FILE__, __LINE__, msg); \
		}                                                             \
	} while (0)

struct Item { int64_t h; Vec3 p; float r; uint32_t layers; };

static std::vector<Item> random_items(std::mt19937 &rng, int n, float extent, float rmax) {
	std::uniform_real_distribution<float> u(-extent, extent), uy(-2.0f, 2.0f), ur(0.0f, rmax);
	std::vector<Item> out;
	for (int i = 0; i < n; i++) out.push_back({int64_t(i * 7 + 3), Vec3(u(rng), uy(rng), u(rng)), ur(rng), 1u << (i % 3)});
	// Two on the same spot and one far away, every time.
	out.push_back({100001, Vec3(1, 0, 1), 0.5f, 1});
	out.push_back({100002, Vec3(1, 0, 1), 0.5f, 1});
	out.push_back({100003, Vec3(9.0e7f, 0, -9.0e7f), 1.0f, 1});
	return out;
}

static void fill(SpatialIndex &s, const std::vector<Item> &items) {
	for (const Item &it : items) s.set(it.h, it.p, it.r, it.layers);
}

static float surf(const Item &it, Vec3 c) { return std::max(0.0f, (it.p - c).length() - it.r); }

static void test_queries_match_brute_force() {
	std::mt19937 rng(7);
	for (float cell : {0.25f, 2.0f, 50.0f}) {
		for (int scene = 0; scene < 6; scene++) {
			const auto items = random_items(rng, 40 + scene * 150, 10.0f + scene * 8.0f, scene % 2 ? 3.0f : 0.6f);
			SpatialIndex s;
			s.set_cell_size(cell);
			fill(s, items);
			std::uniform_real_distribution<float> u(-30.0f, 30.0f), ur(0.0f, 6.0f);
			bool ok_sphere = true, ok_near = true, ok_box = true, ok_sweep = true;
			for (int q = 0; q < 60; q++) {
				const Vec3 c(u(rng), u(rng) * 0.1f, u(rng));
				const float r = ur(rng);
				const uint32_t layers = q % 4 == 0 ? 2u : SpatialIndex::ALL_LAYERS;
				// sphere
				std::vector<std::pair<float, int64_t>> want;
				for (const Item &it : items)
					if ((it.layers & layers) && (it.p - c).length_sq() <= (r + it.r) * (r + it.r)) want.push_back({surf(it, c), it.h});
				std::sort(want.begin(), want.end());
				std::vector<int64_t> got;
				s.query_sphere(c, r, layers, 0, got);
				if (got.size() != want.size()) ok_sphere = false;
				for (size_t k = 0; ok_sphere && k < got.size(); k++) ok_sphere = got[k] == want[k].second;
				// nearest 5 within r * 3, ignoring the first item
				std::vector<std::pair<float, int64_t>> nw;
				for (const Item &it : items)
					if ((it.layers & layers) && it.h != items[0].h && surf(it, c) <= r * 3.0f) nw.push_back({surf(it, c), it.h});
				std::sort(nw.begin(), nw.end());
				if (nw.size() > 5) nw.resize(5);
				s.nearest(c, 5, r * 3.0f, layers, items[0].h, got);
				if (got.size() != nw.size()) ok_near = false;
				for (size_t k = 0; ok_near && k < got.size(); k++) ok_near = got[k] == nw[k].second;
				// unlimited nearest: the single nearest anywhere
				s.nearest(c, 1, INFINITY, layers, 0, got);
				std::pair<float, int64_t> best{INFINITY, 0};
				for (const Item &it : items)
					if (it.layers & layers) best = std::min(best, {surf(it, c), it.h});
				if (got.size() != 1 || got[0] != best.second) ok_near = false;
				// box
				const Vec3 lo(c.x - r, -1.0f, c.z - r * 0.5f), hi(c.x + r * 0.7f, 1.0f, c.z + r);
				std::vector<int64_t> bw;
				for (const Item &it : items) {
					if (!(it.layers & layers)) continue;
					const Vec3 cl(std::min(std::max(it.p.x, lo.x), hi.x), std::min(std::max(it.p.y, lo.y), hi.y), std::min(std::max(it.p.z, lo.z), hi.z));
					if ((it.p - cl).length_sq() <= it.r * it.r) bw.push_back(it.h);
				}
				std::sort(bw.begin(), bw.end());
				s.query_box(lo, hi, layers, got);
				if (got != bw) ok_box = false;
				// sweep: short and very long segments, thin and fat
				const Vec3 to = q % 3 == 0 ? Vec3(-c.x * 3.0f, 0.0f, c.z * -2.0f) : c + Vec3(u(rng) * 0.2f, 0.0f, u(rng) * 0.2f);
				const float sr = q % 2 ? 0.0f : 0.4f;
				std::vector<SpatialHit> hits;
				s.sweep(c, to, sr, layers, nullptr, 0, 0, hits);
				std::vector<std::pair<float, int64_t>> sw;
				const Vec3 d = to - c;
				for (const Item &it : items) {
					if (!(it.layers & layers)) continue;
					const float R = sr + it.r;
					// brute force: sample the closest approach analytically
					const float dd = d.length_sq();
					const Vec3 m = c - it.p;
					if (m.length_sq() <= R * R) { sw.push_back({0.0f, it.h}); continue; }
					if (dd <= 0.0f) continue;
					const float b = m.dot(d), cc = m.length_sq() - R * R, disc = b * b - dd * cc;
					if (b >= 0.0f || disc < 0.0f) continue;
					const float t = (-b - std::sqrt(disc)) / dd;
					if (t <= 1.0f) sw.push_back({t, it.h});
				}
				std::sort(sw.begin(), sw.end());
				if (hits.size() != sw.size()) ok_sweep = false;
				for (size_t k = 0; ok_sweep && k < hits.size(); k++) ok_sweep = hits[k].handle == sw[k].second && hits[k].t == sw[k].first;
			}
			CHECK(ok_sphere, "query_sphere = brute force (same items, same order)");
			CHECK(ok_near, "nearest = brute force");
			CHECK(ok_box, "query_box = brute force");
			CHECK(ok_sweep, "sweep = brute force (same hits, same order, same t)");
			// pairs and separation over everything
			std::vector<int64_t> pw;
			for (size_t i = 0; i < items.size(); i++)
				for (size_t j = 0; j < items.size(); j++) {
					if (i == j || items[i].h > items[j].h) continue;
					const float sum = items[i].r + items[j].r + 0.1f;
					if ((items[i].p - items[j].p).length_sq() < sum * sum) { pw.push_back(items[i].h); pw.push_back(items[j].h); }
				}
			std::vector<std::pair<int64_t, int64_t>> pp;
			for (size_t k = 0; k < pw.size(); k += 2) pp.push_back({pw[k], pw[k + 1]});
			std::sort(pp.begin(), pp.end());
			pw.clear();
			for (auto &x : pp) { pw.push_back(x.first); pw.push_back(x.second); }
			std::vector<int64_t> got;
			s.pairs(0.1f, SpatialIndex::ALL_LAYERS, got);
			CHECK(got == pw, "pairs = brute force");
		}
	}
}

static void test_separation_and_order_independence() {
	std::mt19937 rng(11);
	auto items = random_items(rng, 400, 12.0f, 0.8f);
	SpatialIndex a, b;
	a.set_cell_size(1.0f);
	b.set_cell_size(3.0f);
	fill(a, items);
	std::vector<Item> shuffled = items;
	std::shuffle(shuffled.begin(), shuffled.end(), rng);
	fill(b, shuffled);
	std::vector<int64_t> hs;
	for (auto &it : items) hs.push_back(it.h);
	std::vector<Vec3> sa, sb;
	a.separation(hs.data(), hs.size(), SpatialIndex::ALL_LAYERS, true, sa);
	b.separation(hs.data(), hs.size(), SpatialIndex::ALL_LAYERS, true, sb);
	CHECK(std::memcmp(sa.data(), sb.data(), sa.size() * sizeof(Vec3)) == 0,
			"separation is bit for bit the same whatever the insertion order and cell size");
	// Against the formula, summed in handle order.
	bool ok = true;
	for (size_t k = 0; k < items.size(); k++) {
		std::vector<std::pair<int64_t, Vec3>> ps;
		for (auto &o : items) {
			if (o.h == items[k].h) continue;
			Vec3 d = items[k].p - o.p;
			d.y = 0.0f;
			const float s = items[k].r + o.r, l = d.length();
			if (s <= 0.0f || l * l >= s * s) continue;
			Vec3 dir = l > 1e-6f ? d * (1.0f / l) : Vec3(items[k].h < o.h ? 1.0f : -1.0f, 0, 0);
			ps.push_back({o.h, dir * ((s - l) / s)});
		}
		std::sort(ps.begin(), ps.end(), [](auto &x, auto &y) { return x.first < y.first; });
		Vec3 sum;
		for (auto &p : ps) sum += p.second;
		if (std::memcmp(&sum, &sa[k], sizeof(Vec3)) != 0) ok = false;
	}
	CHECK(ok, "separation = the formula, exactly");
	CHECK(sa[items.size() - 3].x != 0.0f && sa[items.size() - 2].x == -sa[items.size() - 3].x,
			"two bodies on one spot are pushed apart along x, in opposite directions");
	std::vector<int64_t> qa, qb;
	a.query_sphere(Vec3(0, 0, 0), 5.0f, SpatialIndex::ALL_LAYERS, 0, qa);
	b.query_sphere(Vec3(0, 0, 0), 5.0f, SpatialIndex::ALL_LAYERS, 0, qb);
	CHECK(qa == qb && !qa.empty(), "answers do not depend on insertion order or cell size");
}

static void test_edits() {
	SpatialIndex s;
	CHECK(!s.set(0, Vec3(), 1.0f, 1), "handle 0 is refused");
	CHECK(!s.set(5, Vec3(NAN, 0, 0), 1.0f, 1), "a NaN position is refused");
	CHECK(!s.set(5, Vec3(), -1.0f, 1), "a negative radius is refused");
	CHECK(!s.set_cell_size(0.0f) && s.cell_size() == 2.0f, "cell size 0 is refused");
	CHECK(s.set(5, Vec3(0, 0, 0), 1.0f, 1) && s.set(6, Vec3(3, 0, 0), 1.0f, 1), "two items");
	std::vector<int64_t> got;
	s.query_sphere(Vec3(0, 0, 0), 0.5f, 1, 0, got);
	CHECK(got.size() == 1 && got[0] == 5, "query finds the first");
	CHECK(s.move(5, Vec3(10, 0, 0)), "move");
	s.query_sphere(Vec3(0, 0, 0), 0.5f, 1, 0, got);
	CHECK(got.empty(), "a moved item is found where it went, not where it was");
	CHECK(s.remove(6) && !s.has(6) && s.size() == 1 && !s.remove(6), "remove, once");
	s.query_sphere(Vec3(10, 0, 0), 0.1f, 1, 0, got);
	CHECK(got.size() == 1 && got[0] == 5, "the remaining item is still found after a removal");
	CHECK(!s.move(99, Vec3()), "moving an unknown handle fails");
	s.set(5, Vec3(10, 0, 0), 4.0f, 1);
	s.query_sphere(Vec3(15, 0, 0), 1.5f, 1, 0, got);
	CHECK(got.size() == 1, "set on an existing handle updates its radius (a big item is found from afar)");
	s.clear();
	s.query_sphere(Vec3(10, 0, 0), 100.0f, 1, 0, got);
	CHECK(got.empty() && s.size() == 0, "clear");
}

static void test_sweep_details() {
	SpatialIndex s;
	s.set(1, Vec3(5, 0, 0), 1.0f, 1);
	s.set(2, Vec3(10, 0, 0), 1.0f, 1);
	s.set(3, Vec3(0, 0, 0), 0.5f, 1);
	std::vector<SpatialHit> h;
	s.sweep(Vec3(0, 0, 0), Vec3(20, 0, 0), 0.0f, 1, nullptr, 0, 0, h);
	CHECK(h.size() == 3 && h[0].handle == 3 && h[0].t == 0.0f, "a segment starting inside an item hits it at t 0");
	CHECK(h[1].handle == 1 && std::fabs(h[1].t - 0.2f) < 1e-6f && std::fabs(h[1].point.x - 4.0f) < 1e-5f && h[1].normal.x < -0.999f,
			"hit point and normal are on the item's surface, facing the shot");
	const int64_t ign[] = {3, 1};
	s.sweep(Vec3(0, 0, 0), Vec3(20, 0, 0), 0.0f, 1, ign, 2, 0, h);
	CHECK(h.size() == 1 && h[0].handle == 2, "ignored items are skipped");
	s.sweep(Vec3(0, 0, 0), Vec3(20, 0, 0), 0.0f, 1, nullptr, 0, 2, h);
	CHECK(h.size() == 2, "max_hits");
	s.sweep(Vec3(0, 3, 0), Vec3(20, 3, 0), 0.0f, 1, nullptr, 0, 0, h);
	CHECK(h.empty(), "a shot passing over everything hits nothing");
	s.sweep(Vec3(0, 1.2f, 0), Vec3(20, 1.2f, 0), 0.25f, 1, nullptr, 0, 0, h);
	CHECK(h.size() == 2 && h[0].handle == 1, "a fat shot grazing the tops hits (radius counts)");
}

static void test_projectiles() {
	SpatialIndex t;
	t.set(10, Vec3(10, 1, 0), 0.5f, 1);
	t.set(11, Vec3(20, 1, 0), 0.5f, 1);
	t.set(12, Vec3(30, 1, 0), 0.5f, 1);
	t.set(99, Vec3(0, 1, 0), 0.5f, 1);  // the shooter
	Projectiles p;
	p.set_gravity(Vec3(0, 0, 0));
	ProjectileDesc d;
	d.pos = Vec3(0, 1, 0);
	d.vel = Vec3(100, 0, 0);
	d.damage = 7.0f;
	d.owner = 99;
	d.tag = 4;
	const uint64_t a = p.spawn(d);
	CHECK(a != 0 && p.alive(a), "spawn");
	p.step(1.0f / 60.0f, &t);
	CHECK(p.events().empty(), "it does not hit its owner, which it starts inside");
	for (int i = 0; i < 10 && p.events().empty(); i++) p.step(1.0f / 60.0f, &t);
	CHECK(p.events().size() == 1 && p.events()[0].target == 10 && p.events()[0].kind == PROJECTILE_HIT && p.events()[0].stopped &&
			p.events()[0].damage == 7.0f && p.events()[0].tag == 4 && std::fabs(p.events()[0].point.x - 9.5f) < 1e-4f,
			"hits the first target where its surface is, with its damage and tag");
	CHECK(!p.alive(a) && p.size() == 0, "and is gone");

	d.pierce = 1;
	const uint64_t b = p.spawn(d);
	CHECK(b != a && b != 0, "a reused slot gets a new id");
	std::vector<ProjectileEvent> all;
	for (int i = 0; i < 40 && p.alive(b); i++) {
		p.step(1.0f / 60.0f, &t);
		all.insert(all.end(), p.events().begin(), p.events().end());
	}
	CHECK(all.size() == 2 && all[0].target == 10 && !all[0].stopped && all[1].target == 11 && all[1].stopped,
			"pierce 1 passes through one target and stops in the next, hitting each once");

	// Very fast and thin: no tunnelling.
	d.pierce = 0;
	d.vel = Vec3(3000, 0, 0);
	d.radius = 0.0f;
	p.spawn(d);
	p.step(1.0f / 30.0f, &t);
	CHECK(p.events().size() == 1 && p.events()[0].target == 10, "3 km/s over 100 m in one step still hits the first target");

	// The world in the way.
	p.set_world_cast([](const Vec3 &from, const Vec3 &to, float, float &tt, Vec3 &pt, Vec3 &n) {
		const float wall = 15.0f;
		if ((from.x - wall) * (to.x - wall) > 0.0f) return false;
		tt = (wall - from.x) / (to.x - from.x);
		pt = from + (to - from) * tt;
		n = Vec3(-1, 0, 0);
		return true;
	});
	d.vel = Vec3(100, 0, 0);
	d.pierce = 5;
	p.spawn(d);
	all.clear();
	for (int i = 0; i < 40 && p.size(); i++) {
		p.step(1.0f / 60.0f, &t);
		all.insert(all.end(), p.events().begin(), p.events().end());
	}
	CHECK(all.size() == 2 && all[0].target == 10 && all[1].kind == PROJECTILE_WORLD && std::fabs(all[1].point.x - 15.0f) < 1e-4f &&
			all[1].normal.x == -1.0f, "a target before the wall is hit, the wall stops it, nothing behind the wall is hit");
	p.set_world_cast(nullptr);

	// Gravity and expiry: semi-implicit Euler, exactly.
	Projectiles g;
	g.set_gravity(Vec3(0, -10, 0));
	ProjectileDesc gd;
	gd.vel = Vec3(1, 10, 0);
	gd.gravity_scale = 1.0f;
	gd.life = 0.5f;
	const uint64_t gid = g.spawn(gd);
	float y = 0, vy = 10;
	for (int i = 0; i < 10; i++) {
		g.step(0.05f, nullptr);
		vy += -10.0f * 0.05f;
		y += vy * 0.05f;
	}
	CHECK(g.size() == 0 && g.events().size() == 1 && g.events()[0].kind == PROJECTILE_EXPIRED && g.events()[0].point.y == y,
			"an arc under gravity expires after its life, where the integration says");
	(void)gid;

	ProjectileDesc bad = d;
	bad.life = -1.0f;
	CHECK(g.spawn(bad) == 0, "a negative life is refused");
	bad = d;
	bad.vel = Vec3(INFINITY, 0, 0);
	CHECK(g.spawn(bad) == 0, "an infinite velocity is refused");
	const uint64_t r = g.spawn(d);
	CHECK(g.remove(r) && !g.alive(r) && !g.remove(r), "remove, once");
}

static uint64_t run_hash(uint32_t seed) {
	std::mt19937 rng(seed);
	std::uniform_real_distribution<float> u(-20.0f, 20.0f), uv(-30.0f, 30.0f);
	SpatialIndex t;
	t.set_cell_size(1.5f);
	for (int i = 1; i <= 300; i++) t.set(i, Vec3(u(rng), 0.5f, u(rng)), 0.4f, 1);
	Projectiles p;
	uint64_t h = 1469598103934665603ull;
	auto mix = [&](const void *b, size_t n) {
		for (size_t k = 0; k < n; k++) h = (h ^ ((const uint8_t *)b)[k]) * 1099511628211ull;
	};
	for (int step = 0; step < 300; step++) {
		for (int k = 0; k < 4; k++) {
			ProjectileDesc d;
			d.pos = Vec3(u(rng), 1.0f, u(rng));
			d.vel = Vec3(uv(rng), uv(rng) * 0.1f, uv(rng));
			d.gravity_scale = (k & 1) ? 1.0f : 0.0f;
			d.pierce = k == 3 ? 2 : 0;
			d.life = 1.5f;
			p.spawn(d);
		}
		// The targets drift, so the index rebuilds every step.
		for (int i = 1; i <= 300; i++) {
			Vec3 q;
			float r;
			uint32_t l;
			t.get(i, q, r, l);
			t.move(i, Vec3(q.x + 0.01f, q.y, q.z));
		}
		p.step(1.0f / 60.0f, &t);
		for (auto &e : p.events()) {
			mix(&e.id, sizeof e.id);
			mix(&e.target, sizeof e.target);
			mix(&e.point, sizeof e.point);
			mix(&e.kind, sizeof e.kind);
		}
	}
	return h;
}

static void test_determinism() {
	CHECK(run_hash(3) == run_hash(3), "same inputs, same events, bit for bit");
	CHECK(run_hash(3) != run_hash(4), "and a different scene gives different events (the hash sees them)");
}

int main() {
	test_queries_match_brute_force();
	test_separation_and_order_independence();
	test_edits();
	test_sweep_details();
	test_projectiles();
	test_determinism();
	std::printf("%d checks, %d failed\n", checks, failures);
	std::printf(failures ? "SPATIAL TESTS FAILED\n" : "SPATIAL TESTS OK\n");
	return failures ? 1 : 0;
}
