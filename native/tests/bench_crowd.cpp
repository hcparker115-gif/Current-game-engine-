// Crowd benchmarks on a Sentinel-Rise-sized map (60x34, ~18% ruins) and on a
// big open grid. Run with --json for tools/perf_gate.py; see src/core/perf.h.
#include "crowd.h"
#include "drandom.h"
#include "perf.h"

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
	return perf::run_cli(argc, argv, s);
}
