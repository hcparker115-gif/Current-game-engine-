// Crowd benchmarks on a Sentinel-Rise-sized map (60x34, ~18% ruins) and on a
// big open grid. Run with --json for tools/perf_gate.py; see src/core/perf.h.
#include "crowd.h"
#include "drandom.h"
#include "perf.h"
#include "projectiles.h"
#include "spatial_index.h"

#include <atomic>
#include <functional>
#include <memory>
#include <thread>
#include <vector>

using namespace current;

namespace {

constexpr int W = 60, H = 34;
constexpr float T = 32.0f;

void use_threads(Crowd &c, int threads) {
	if (threads <= 1) return;
	c.set_parallel([threads](int count, const std::function<void(int)> &fn) {
		std::atomic<int> next{0};
		std::vector<std::thread> ts;
		for (int t = 0; t < threads; t++)
			ts.emplace_back([&] { for (int k; (k = next.fetch_add(1)) < count;) fn(k); });
		for (auto &t : ts) t.join();
	});
}

// The battlefield: ruins in the right two thirds, a goal on the left, soldiers
// in the middle, agents scattered over reachable cells and recycled on arrival.
// civ_every > 0: every civ_every-th agent is a civilian (no shelter, so they
// keep fleeing and being chased: the costliest case).
std::unique_ptr<Crowd> battlefield(int agents, int threads, int civ_every = 0) {
	auto c = std::make_unique<Crowd>();
	c->seed(7);
	use_threads(*c, threads);
	Rng rng;
	rng.seed(1);
	GridField &g = c->grid();
	g.resize(W, H, T);
	std::vector<uint8_t> b(W * H, 0);
	for (int i = 0; i < W * H; i++) {
		const int x = i % W;
		if (x > 12 && x < W - 3 && rng.below(100) < 18) b[i] = 1;
	}
	g.set_blocked(b);
	std::vector<int32_t> goal;
	for (int y = 15; y < 19; y++)
		for (int x = 5; x < 11; x++) goal.push_back(y * W + x);
	g.set_goal(goal);
	g.rebuild();
	c->set_goal_rect({5 * T, 15 * T}, {6 * T, 4 * T});
	c->set_recycle(true, {(W - 12) * T, 1 * T}, {10 * T, (H - 2) * T});
	CrowdKind k;
	k.speed = 2.1f;
	k.radius = 0.32f;
	c->add_kind(k);
	CrowdKind civ;
	civ.civilian = true;
	civ.speed = 1.8f;
	civ.radius = 0.28f;
	c->add_kind(civ);
	std::vector<CrowdTarget> targets;
	for (int s = 0; s < 30; s++) targets.push_back({int64_t(s + 1), TARGET_SOLDIER, {(14 + s % 6) * T, (8 + s) * T * 0.5f}, {0, 0}, 13});
	c->set_targets(targets);
	c->set_frozen(true);
	for (int placed = 0; placed < agents;) {
		const int x = 16 + int(rng.below(W - 18)), y = 1 + int(rng.below(H - 2));
		if (b[y * W + x] || g.distance(y * W + x) >= GridField::UNREACHABLE) continue;
		c->spawn(civ_every > 0 && placed % civ_every == 0 ? 1 : 0, g.center_of(y * W + x), 14, 5, 0.9f, false);
		placed++;
	}
	return c;
}

void crowd_step(perf::Run &r, int agents, int threads, int civ_every = 0) {
	auto c = battlefield(agents, threads, civ_every);
	r.items(agents);
	auto step = [&] {
		c->step(Crowd::FIXED_DT);
		c->attacks().clear();
	};
	r.warmup(60, step);  // let the crowd spread out
	r.measure(300, step);
}

// A big open world: 2048x2048 tiles, agents spread thin. The spatial hash
// must cost O(agents), not O(cells).
void big_world(perf::Run &r, int agents) {
	constexpr int S = 2048;
	Crowd c;
	c.seed(3);
	GridField &g = c.grid();
	g.resize(S, S, 16);
	Rng rng;
	rng.seed(4);
	std::vector<uint8_t> b(size_t(S) * S);
	for (auto &v : b) v = rng.below(100) < 10;
	const int goal = (S / 2) * S + S / 2;
	b[goal] = 0;
	g.set_blocked(b);
	g.set_goal({goal});
	c.rebuild_fields();
	c.set_goal_rect(g.center_of(goal), {16, 16});
	c.set_frozen(true);
	CrowdKind k;
	c.add_kind(k);
	for (int placed = 0; placed < agents;) {
		const int i = int(rng.below(S * S));
		if (b[i]) continue;
		c.spawn(0, g.center_of(i), 10, 1, 1, false);
		placed++;
	}
	r.items(agents);
	auto step = [&] { c.step(Crowd::FIXED_DT); };
	r.warmup(10, step);
	r.measure(100, step);
}

// Rebuilding the flow field after a wall breaks, on a size x size grid.
void field_rebuild(perf::Run &r, int size) {
	GridField g;
	g.resize(size, size, T);
	Rng rng;
	rng.seed(2);
	std::vector<uint8_t> b(size_t(size) * size, 0);
	for (auto &v : b) v = rng.below(100) < 15;
	b[0] = 0;
	g.set_blocked(b);
	g.set_goal({0});
	r.items((long long)size * size);
	int flip = 1;
	auto rebuild = [&] {
		b[flip] = !b[flip];  // something changes every time, as in play
		g.set_blocked(b);
		g.rebuild();
		flip = 1 + (flip * 7919) % (size * size - 1);
	};
	r.warmup(3, rebuild);
	r.measure(size >= 256 ? 20 : 200, rebuild);
}

// Gameplay modules (SpatialQuery and ProjectileSim cores), at the density of a busy
// Fracture Line wave: bodies 0.7 to 1.4 across, the arena growing with the horde.
std::vector<Vec3> bodies(int n, Rng &rng, std::vector<float> *radii = nullptr) {
	const float side = std::sqrt(float(n)) * 3.0f;
	std::vector<Vec3> p(n);
	for (int i = 0; i < n; i++) {
		p[i] = Vec3(rng.next_float() * 2 * side - side, 0, rng.next_float() * 2 * side - side);
		if (radii) radii->push_back((0.7f + rng.next_float() * 0.7f) * 0.45f);
	}
	return p;
}

// Every body moves, then every body's separation push: one frame of a horde.
void separation(perf::Run &r, int n) {
	Rng rng;
	rng.seed(5);
	std::vector<float> rad;
	std::vector<Vec3> p = bodies(n, rng, &rad);
	SpatialIndex idx;
	idx.set_cell_size(2.0f);
	std::vector<int64_t> h(n);
	for (int i = 0; i < n; i++) idx.set(h[i] = i + 1, p[i], rad[i], 1);
	std::vector<Vec3> out;
	int f = 0;
	r.items(n);
	auto frame = [&] {
		f++;
		for (int i = 0; i < n; i++) idx.move(h[i], p[i] + Vec3(std::sin(f * 0.1f + i), 0, std::cos(f * 0.13f + i)) * 0.05f);
		idx.separation(h.data(), h.size(), SpatialIndex::ALL_LAYERS, true, out);
	};
	r.warmup(10, frame);
	r.measure(200, frame);
}

// n/10 shooters each find their nearest of n bodies.
void nearest(perf::Run &r, int n) {
	Rng rng;
	rng.seed(6);
	std::vector<Vec3> p = bodies(n, rng);
	SpatialIndex idx;
	idx.set_cell_size(4.0f);
	for (int i = 0; i < n; i++) idx.set(i + 1, p[i], 0.0f, 1);
	std::vector<Vec3> shooters(n / 10);
	for (auto &s : shooters) s = Vec3(rng.next_float() * 40 - 20, 0, rng.next_float() * 40 - 20);
	std::vector<int64_t> out;
	r.items((long long)shooters.size());
	auto frame = [&] {
		for (const Vec3 &s : shooters) idx.nearest(s, 1, INFINITY, SpatialIndex::ALL_LAYERS, 0, out);
	};
	r.warmup(10, frame);
	r.measure(200, frame);
}

// n shots against 400 target spheres, topped up as they hit or expire.
void projectiles(perf::Run &r, int n) {
	Rng rng;
	rng.seed(7);
	const float side = std::sqrt(float(n)) * 4.0f;
	SpatialIndex targets;
	for (int i = 0; i < 400; i++) targets.set(i + 1, Vec3(rng.next_float() * 2 * side - side, 1, rng.next_float() * 2 * side - side), 0.5f, 1);
	Projectiles ps;
	ps.set_gravity(Vec3(0, 0, 0));
	auto top_up = [&] {
		while (ps.size() < size_t(n)) {
			ProjectileDesc d;
			d.pos = Vec3(rng.next_float() * 2 * side - side, 0.5f + rng.next_float() * 2.5f, rng.next_float() * 2 * side - side);
			d.vel = Vec3(rng.next_float() * 40 - 20, rng.next_float() * 4 - 2, rng.next_float() * 40 - 20);
			d.radius = 0.05f;
			d.life = 2.0f;
			d.damage = 1.0f;
			ps.spawn(d);
		}
	};
	r.items(n);
	auto frame = [&] {
		top_up();
		ps.step(1.0f / 60.0f, &targets);
	};
	r.warmup(30, frame);
	r.measure(300, frame);
}

} // namespace

int main(int argc, char **argv) {
	perf::Suite s("crowd");
	for (int n : {1000, 5000, 20000, 50000})
		s.add("step/agents=" + std::to_string(n), [n](perf::Run &r) { crowd_step(r, n, 1); });
	for (int n : {20000, 50000})
		s.add("step/agents=" + std::to_string(n) + "/threads=4", [n](perf::Run &r) { crowd_step(r, n, 4); });
	s.add("step/agents=5000/world=2048x2048", [](perf::Run &r) { big_world(r, 5000); });
	s.add("step/agents=20000/civilians=1in3", [](perf::Run &r) { crowd_step(r, 20000, 1, 3); });
	for (int size : {64, 256})
		s.add("field_rebuild/" + std::to_string(size) + "x" + std::to_string(size), [size](perf::Run &r) { field_rebuild(r, size); });
	for (int n : {400, 4000})
		s.add("separation/bodies=" + std::to_string(n), [n](perf::Run &r) { separation(r, n); });
	s.add("nearest/bodies=4000/shooters=400", [](perf::Run &r) { nearest(r, 4000); });
	s.add("projectiles/shots=1000/targets=400", [](perf::Run &r) { projectiles(r, 1000); });
	return perf::run_cli(argc, argv, s);
}
