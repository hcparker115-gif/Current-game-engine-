// Unit tests for the engine-free crowd core. Build: see SConstruct `tests` target
// or: g++ -std=c++17 -O2 -Isrc/core tests/test_crowd.cpp src/core/*.cpp
#include "crowd.h"
#include "drandom.h"

#include <cmath>
#include <cstdio>
#include <queue>
#include <set>
#include <tuple>

using namespace current;

#include <atomic>
#include <thread>
// Test-side parallel-for: N std::threads pulling chunk indices.
static Crowd::ParallelFor thread_pool(int threads) {
	return [threads](int count, const std::function<void(int)> &fn) {
		std::atomic<int> next{0};
		std::vector<std::thread> ts;
		for (int t = 0; t < threads; t++)
			ts.emplace_back([&] { for (int c; (c = next.fetch_add(1)) < count;) fn(c); });
		for (auto &t : ts) t.join();
	};
}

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

static const float T = 32.0f;

// 20x10 map, goal on the left (x=0..1), a terrain wall at x=10 with a gap at y=8.
static void make_map(Crowd &c) {
	GridField &g = c.grid();
	g.resize(20, 10, T);
	std::vector<uint8_t> b(200, 0);
	for (int y = 0; y < 10; y++) {
		if (y != 8) b[y * 20 + 10] = 1;
	}
	g.set_blocked(b);
	std::vector<int32_t> goal;
	for (int y = 0; y < 10; y++) {
		goal.push_back(y * 20 + 0);
		goal.push_back(y * 20 + 1);
	}
	g.set_goal(goal);
	g.rebuild();
	c.set_goal_rect({0, 0}, {2 * T, 10 * T});
	CrowdKind grunt;
	grunt.name = "grunt";
	grunt.speed = 2.1f;
	grunt.radius = 0.32f;
	c.add_kind(grunt);
	CrowdKind spitter = grunt;
	spitter.name = "spitter";
	spitter.range = 6.0f;
	c.add_kind(spitter);
	CrowdKind runner = grunt;
	runner.name = "runner";
	runner.hunt_civilians = 9.0f;
	c.add_kind(runner);
}

static void test_flow_field() {
	std::printf("flow field\n");
	Crowd c;
	make_map(c);
	const GridField &g = c.grid();
	CHECK(g.distance(g.index(0, 0)) == 0, "goal cells are distance 0");
	CHECK(g.distance(g.index(10, 0)) == GridField::UNREACHABLE, "terrain is unreachable");
	CHECK(g.distance(g.index(15, 0)) < GridField::UNREACHABLE, "far side reachable through the gap");
	// Walk the next-table from the far corner: must reach the goal without touching terrain.
	int i = g.index(19, 0), steps = 0;
	bool used_gap = false;
	while (g.distance(i) != 0 && steps < 200) {
		int n = g.next(i);
		CHECK(n != i, "next-table never stalls on a reachable cell");
		if (n == i) break;
		CHECK(!g.blocked(n % 20, n / 20), "path never enters terrain");
		if (n % 20 == 10) used_gap = (n / 20 == 8);
		i = n;
		steps++;
	}
	CHECK(g.distance(i) == 0, "following next reaches the goal");
	CHECK(used_gap, "path goes through the gap");
}

static void test_walls() {
	std::printf("breakable walls\n");
	Crowd c;
	make_map(c);
	GridField &g = c.grid();
	std::vector<int64_t> walls(200, 0);
	walls[g.index(10, 8)] = 77;  // plug the gap with a structure
	g.set_walls(walls);
	g.rebuild();
	CHECK(g.distance(g.index(15, 5)) < GridField::UNREACHABLE, "walls are passable for the field, at a cost");
	uint32_t id = c.spawn(0, g.center_of(g.index(12, 8)), 10, 5, 1.0f, false);
	std::vector<CrowdTarget> targets = {{77, TARGET_STRUCTURE, {10 * T, 8 * T}, {T, T}, 2.0f}};
	c.set_targets(targets);
	int hits = 0;
	for (int s = 0; s < 600; s++) {
		c.step(Crowd::FIXED_DT);
		for (auto &a : c.attacks()) hits += a.target == 77;
		c.attacks().clear();
		Vec2 p = c.position(id);
		CHECK(!g.solid_at(p), "agent never stands inside terrain or a wall");
		if (g.solid_at(p)) break;
	}
	CHECK(hits > 0, "agent attacks the wall that blocks its path");
}

static void test_reach_goal_and_determinism() {
	std::printf("reaching the goal, determinism\n");
	auto run = [](uint64_t seed, int *goal_hits) {
		Crowd c;
		c.seed(seed);
		make_map(c);
		for (int k = 0; k < 300; k++) {
			c.spawn(0, {(15.0f + (k % 4)) * T, (1.0f + (k % 8)) * T}, 14, 5, 0.9f, false);
		}
		*goal_hits = 0;
		for (int s = 0; s < 60 * 20; s++) {
			c.step(Crowd::FIXED_DT);
			for (auto &a : c.attacks()) *goal_hits += a.target == 0;
			c.attacks().clear();
		}
		return c.checksum();
	};
	int h1 = 0, h2 = 0, h3 = 0;
	uint64_t a = run(42, &h1), b = run(42, &h2);
	(void)h3;
	CHECK(a == b, "same seed and inputs -> identical state");
	CHECK(h1 > 100, "crowd reaches and attacks the goal");
	CHECK(h1 == h2, "same number of goal attacks");
}

static void test_separation() {
	std::printf("separation\n");
	Crowd c;
	make_map(c);
	c.set_frozen(true);
	std::vector<uint32_t> ids;
	for (int k = 0; k < 40; k++) ids.push_back(c.spawn(0, {5.5f * T, 5.5f * T}, 14, 5, 1, false));
	for (int s = 0; s < 120; s++) c.step(Crowd::FIXED_DT);
	float min_d = 1e9f;
	for (size_t i = 0; i < ids.size(); i++)
		for (size_t j = i + 1; j < ids.size(); j++) {
			Vec2 d = c.position(ids[i]) - c.position(ids[j]);
			min_d = std::min(min_d, std::sqrt(d.length_sq()));
		}
	char buf[96];
	std::snprintf(buf, sizeof buf, "stacked agents spread out (closest pair %.1f px)", min_d);
	CHECK(min_d > 2.0f, buf);
}

static void test_damage_and_ids() {
	std::printf("damage, deaths, ids\n");
	Crowd c;
	make_map(c);
	uint32_t a = c.spawn(0, {5 * T, 5 * T}, 14, 5, 1, false);
	uint32_t b = c.spawn(0, {6 * T, 5 * T}, 14, 5, 1, false);
	uint32_t far = c.spawn(0, {15 * T, 5 * T}, 14, 5, 1, false);
	CHECK(c.nearest({5 * T, 5 * T}, T) == a, "nearest finds the closest");
	CHECK(c.nearest({12 * T, 1 * T}, T) == Crowd::INVALID, "nearest respects radius");
	c.damage(a, 5);
	CHECK(c.alive(a), "partial damage keeps it alive");
	c.damage(a, 10);
	CHECK(!c.alive(a), "lethal damage kills");
	CHECK(c.deaths().size() == 1 && c.deaths()[0].agent_id == a, "death event emitted once");
	c.damage(a, 10);
	CHECK(c.deaths().size() == 1, "damaging the dead does nothing");
	c.step(Crowd::FIXED_DT);
	CHECK(c.count() == 2, "dead agents are compacted out");
	CHECK(c.alive(b) && c.alive(far), "survivors keep their ids after compaction");
	uint32_t reuse = c.spawn(0, {5 * T, 5 * T}, 14, 5, 1, false);
	CHECK(reuse != a, "a recycled slot gets a new generation, so stale ids stay dead");
	CHECK(!c.alive(a), "stale id still reports dead");
	int n = c.damage_radius({5.5f * T, 5 * T}, 1.2f * T, 100);
	CHECK(n == 2, "damage_radius hits both nearby agents");
	CHECK(c.alive(far), "and not the far one");
}

static void test_segment() {
	std::printf("segment queries (piercing shots)\n");
	Crowd c;
	make_map(c);
	std::vector<uint32_t> line;
	for (int k = 0; k < 5; k++) line.push_back(c.spawn(0, {(3.0f + k) * T, 4.5f * T}, 14, 5, 1, false));
	c.spawn(0, {5 * T, 8.5f * T}, 14, 5, 1, false);  // off the line
	std::vector<SegmentHit> hits;
	c.query_segment({2 * T, 4.5f * T}, {9 * T, 4.5f * T}, 4.0f, 3, hits);
	CHECK(hits.size() == 3, "pierce limit respected");
	CHECK(hits.size() == 3 && hits[0].id == line[0] && hits[1].id == line[1] && hits[2].id == line[2], "hits sorted nearest-first");
	c.query_segment({2 * T, 4.5f * T}, {9 * T, 4.5f * T}, 4.0f, -1, hits);
	CHECK(hits.size() == 5, "unlimited pierce hits the whole line and nothing off it");
}

static void test_targeting() {
	std::printf("targeting and attack events\n");
	Crowd c;
	make_map(c);
	uint32_t g = c.spawn(0, {6 * T, 2 * T}, 14, 5, 0.9f, false);
	uint32_t s = c.spawn(1, {6 * T, 6 * T}, 25, 10, 1.8f, false);
	uint32_t r = c.spawn(2, {8 * T, 4 * T}, 10, 4, 0.6f, false);
	std::vector<CrowdTarget> t = {
		{1001, TARGET_SOLDIER, {4 * T, 2 * T}, {0, 0}, 0.4f * T},
		{2002, TARGET_CIVILIAN, {8 * T, 1 * T}, {0, 0}, 4.0f},
	};
	c.set_targets(t);
	std::set<std::pair<uint32_t, int64_t>> seen;
	bool ranged_ok = false;
	for (int k = 0; k < 240; k++) {
		c.step(Crowd::FIXED_DT);
		for (auto &a : c.attacks()) {
			seen.insert({a.agent_id, a.target});
			if (a.agent_id == s) ranged_ok = a.ranged;
		}
		c.attacks().clear();
	}
	CHECK(seen.count({g, 1001}), "melee grunt closes in and hits the soldier");
	CHECK(seen.count({s, 1001}) && ranged_ok, "spitter hits the soldier from range");
	CHECK(seen.count({r, 2002}), "runner hunts the civilian first");
	c.set_targets({});
	for (int k = 0; k < 60; k++) c.step(Crowd::FIXED_DT);
	c.attacks().clear();
	for (int k = 0; k < 10; k++) c.step(Crowd::FIXED_DT);
	bool stale = false;
	for (auto &a : c.attacks()) stale |= a.target == 1001 || a.target == 2002;
	CHECK(!stale, "targets removed from the list are never attacked again");
}

static void test_advance_time() {
	std::printf("fixed-step clock\n");
	Crowd c;
	make_map(c);
	int steps = 0;
	for (int f = 0; f < 60; f++) steps += c.advance(4.0f / 15.0f);  // 4x speed at 15 fps: 16 s of game time
	char msg[80];
	std::snprintf(msg, sizeof msg, "4x speed at 15 fps keeps every step (%d of 960)", steps);
	CHECK(steps >= 958 && steps <= 960, msg);
	CHECK(c.dropped_seconds() == 0.0, "nothing dropped within the cap");
	c.set_max_steps(4);
	c.advance(1.0f);
	CHECK(c.dropped_seconds() > 0.9, "time beyond the cap is reported, not silently lost");
}

static void test_threads_deterministic() {
	std::printf("threading is deterministic\n");
	auto run = [](int threads, int *attacks) {
		Crowd c;
		c.seed(9);
		make_map(c);
		if (threads > 1) c.set_parallel(thread_pool(threads));
		std::vector<CrowdTarget> t = {{55, TARGET_SOLDIER, {12 * T, 5 * T}, {0, 0}, 12}};
		c.set_targets(t);
		for (int k = 0; k < 3000; k++) c.spawn(k % 3, {(12.0f + (k % 7)) * T + (k % 13), (1.0f + (k % 8)) * T + (k % 5)}, 14, 5, 0.9f, k % 9 == 0);
		*attacks = 0;
		for (int s = 0; s < 300; s++) {
			c.step(Crowd::FIXED_DT);
			*attacks += int(c.attacks().size());
			c.attacks().clear();
			if (s % 50 == 0) c.damage_radius({14 * T, 4 * T}, 2 * T, 6);
		}
		return c.checksum();
	};
	int a1 = 0, a4 = 0, a7 = 0;
	uint64_t s1 = run(1, &a1), s4 = run(4, &a4), s7 = run(7, &a7);
	CHECK(s1 == s4 && s1 == s7, "1, 4 and 7 threads give bit-identical state");
	CHECK(a1 == a4 && a1 == a7 && a1 > 0, "and identical attack streams");
}

// Plain heap Dijkstra with the same rules, to check the bucket queue against.
static std::vector<int32_t> reference_distances(const GridField &g, const std::vector<int32_t> &goal,
		const std::vector<int64_t> &walls, const std::vector<uint8_t> &costs, int32_t cap) {
	static const int DX[8] = {1, -1, 0, 0, 1, 1, -1, -1};
	static const int DY[8] = {0, 0, 1, -1, 1, -1, 1, -1};
	const int w = g.width(), n = g.width() * g.height();
	std::vector<int32_t> d(n, GridField::UNREACHABLE);
	using Item = std::pair<int32_t, int32_t>;
	std::priority_queue<Item, std::vector<Item>, std::greater<Item>> open;
	for (int32_t c : goal) { d[c] = 0; open.push({0, c}); }
	while (!open.empty()) {
		auto [dd, i] = open.top();
		open.pop();
		if (dd > d[i]) continue;
		for (int k = 0; k < (g.diagonals() ? 8 : 4); k++) {
			const int x = i % w + DX[k], y = i / w + DY[k];
			if (g.blocked(x, y) || (k >= 4 && (g.blocked(i % w + DX[k], i / w) || g.blocked(i % w, i / w + DY[k])))) continue;
			const int ni = y * w + x;
			const int32_t nd = dd + (k < 4 ? 10 : 14) + (walls[ni] ? 160 : 0) + (costs.empty() ? 0 : costs[ni]);
			if (nd < d[ni] && nd <= cap) { d[ni] = nd; open.push({nd, ni}); }
		}
	}
	return d;
}

static void test_field_options() {
	std::printf("flow field options (costs, four-way, distance cap)\n");
	// The bucket queue gives exactly the distances of a heap Dijkstra.
	Rng rng;
	rng.seed(5);
	bool all_same = true;
	for (int trial = 0; trial < 60; trial++) {
		GridField g;
		const int w = 5 + int(rng.below(40)), h = 5 + int(rng.below(40));
		g.resize(w, h, 16.0f);
		std::vector<uint8_t> b(w * h), costs(trial % 3 ? w * h : 0);
		std::vector<int64_t> walls(w * h);
		for (int i = 0; i < w * h; i++) {
			b[i] = rng.below(100) < 20;
			walls[i] = rng.below(100) < 5 ? 1 : 0;
		}
		for (auto &c : costs) c = rng.below(100) < 30 ? uint8_t(rng.below(256)) : 0;
		std::vector<int32_t> goal = {int32_t(rng.below(w * h)), int32_t(rng.below(w * h))};
		if (goal[0] == goal[1]) goal.pop_back();
		g.set_blocked(b);
		g.set_walls(walls);
		g.set_costs(costs);
		g.set_goal(goal);
		g.set_diagonals(trial % 4 != 0);
		const int32_t cap = trial % 5 == 0 ? 10 * int32_t(1 + rng.below(20)) : GridField::UNREACHABLE;
		g.set_max_distance(cap);
		g.rebuild();
		if (g.distances() != reference_distances(g, goal, walls, costs, cap)) all_same = false;
	}
	CHECK(all_same, "bucket queue matches heap Dijkstra on 60 random grids");

	// Four-way: a diagonal neighbour is two straight steps away.
	GridField g;
	g.resize(5, 5, 10.0f);
	g.set_goal({g.index(2, 2)});
	g.rebuild();
	CHECK(g.distance(g.index(3, 3)) == GridField::DIAGONAL, "diagonals on by default");
	g.set_diagonals(false);
	g.rebuild();
	CHECK(g.distance(g.index(3, 3)) == 2 * GridField::STRAIGHT, "four-way: diagonal is two steps");
	const int n = g.next(g.index(3, 3));
	CHECK(n == g.index(2, 3) || n == g.index(3, 2), "four-way: next is a straight neighbour");

	// Costs steer around expensive cells; single-cell edits work.
	g.set_diagonals(true);
	g.resize(5, 3, 10.0f);
	g.set_goal({g.index(0, 1)});
	for (int y = 0; y < 3; y++) g.set_cost_cell(g.index(2, y), y == 0 ? 0 : 200);  // mud except the top row
	g.rebuild();
	int i = g.index(4, 1), guard = 0;
	bool through_top = false;
	while (g.distance(i) != 0 && guard++ < 20) {
		i = g.next(i);
		if (i % 5 == 2) through_top = (i / 5 == 0);
	}
	CHECK(through_top, "path detours through the cheap cell");
	g.set_costs({});
	g.rebuild();
	CHECK(g.distance(g.index(4, 1)) == 4 * GridField::STRAIGHT, "clearing costs restores plain distances");
	g.set_blocked_cell(g.index(1, 1), true);
	g.rebuild();
	CHECK(g.distance(g.index(1, 1)) == GridField::UNREACHABLE, "set_blocked_cell blocks one cell");

	// The cap leaves far cells unreachable and stalls them in the next table.
	g.resize(30, 1, 10.0f);
	g.set_goal({0});
	g.set_max_distance(50);
	g.rebuild();
	CHECK(g.distance(5) == 50 && g.distance(6) == GridField::UNREACHABLE, "distance cap");
	CHECK(g.next(20) == 20, "beyond the cap, next stays put");
	g.set_max_distance(0);
	g.rebuild();
	CHECK(g.distance(29) == 290, "cap 0 means no cap");
}

// 30x10 open map, hostile goal on the left, shelter on the right (x = 28..29).
static int make_civ_map(Crowd &c, float civ_speed = 2.0f) {
	GridField &g = c.grid();
	g.resize(30, 10, T);
	std::vector<int32_t> goal, shelter;
	for (int y = 0; y < 10; y++) {
		goal.push_back(y * 30);
		shelter.push_back(y * 30 + 28);
		shelter.push_back(y * 30 + 29);
	}
	g.set_goal(goal);
	c.set_goal_rect({0, 0}, {T, 10 * T});
	c.set_shelters(shelter);
	c.rebuild_fields();
	CrowdKind hostile;
	hostile.name = "hostile";
	hostile.speed = 2.0f;
	hostile.civ_seek = 0.0f;
	hostile.aggro_melee = 0.0f;
	c.add_kind(hostile);  // kind 0
	CrowdKind civ;
	civ.name = "civilian";
	civ.civilian = true;
	civ.speed = civ_speed;
	civ.flee_radius = 4.0f;
	return c.add_kind(civ);  // kind 1
}

static void test_civilians() {
	{
		Crowd c;
		const int ck = make_civ_map(c);
		CHECK(c.shelter_field().distance(28) == 0, "shelter cells are the shelter field's goal");
		const uint32_t id = c.spawn(ck, {5.5f * T, 5.5f * T}, 10, 0, 1, false);
		int steps = 0;
		while (c.saved().empty() && steps < 1200) { c.step(Crowd::FIXED_DT); steps++; }
		CHECK(c.saved().size() == 1 && c.saved()[0].agent_id == id, "civilian walks to the shelter and is saved");
		CHECK(c.saved()[0].pos.x >= 28 * T, "saved at the shelter");
		CHECK(c.deaths().empty(), "being saved is not a death");
		c.step(Crowd::FIXED_DT);
		CHECK(c.count() == 0 && !c.alive(id), "saved civilian leaves the crowd");
		CHECK(c.attacks().empty(), "civilians never attack");
	}
	{
		// Walls the hostiles could break are solid to civilians.
		Crowd c;
		const int ck = make_civ_map(c);
		std::vector<int64_t> walls(300, 0);
		for (int y = 0; y < 10; y++) walls[y * 30 + 20] = 7;
		c.grid().set_walls(walls);
		c.rebuild_fields();
		CHECK(c.shelter_field().distance(5 * 30 + 10) == GridField::UNREACHABLE, "a full wall line cuts civilians off");
		const uint32_t id = c.spawn(ck, {10.5f * T, 5.5f * T}, 10, 0, 1, false);
		for (int s = 0; s < 120; s++) c.step(Crowd::FIXED_DT);
		CHECK(c.alive(id) && std::fabs(c.position(id).x - 10.5f * T) < 1.0f, "no path: the civilian waits");
	}
	{
		// A nearby hostile makes a civilian run faster and away.
		Crowd calm, scared;
		const int ck = make_civ_map(calm);
		make_civ_map(scared);
		const uint32_t a = calm.spawn(ck, {10.5f * T, 5.5f * T}, 10, 0, 1, false);
		const uint32_t b = scared.spawn(ck, {10.5f * T, 5.5f * T}, 10, 0, 1, false);
		scared.set_frozen(true);
		CrowdKind statue;
		statue.speed = 0.0f;
		statue.civ_seek = 0.0f;
		statue.aggro_melee = 0.0f;
		const int sk = scared.add_kind(statue);
		scared.spawn(sk, {8.5f * T, 5.5f * T}, 10, 0, 1, false);
		for (int s = 0; s < 30; s++) { calm.step(Crowd::FIXED_DT); scared.step(Crowd::FIXED_DT); }
		const float dc = calm.position(a).x - 10.5f * T, ds = scared.position(b).x - 10.5f * T;
		CHECK(dc > 0.0f && ds > dc * 1.3f, "fleeing civilians run faster");
	}
	{
		// With no shelter, a civilian runs straight away from the threat.
		Crowd c;
		const int ck = make_civ_map(c);
		c.set_shelters({});
		c.rebuild_fields();
		CrowdKind statue;
		statue.speed = 0.0f;
		statue.civ_seek = 0.0f;
		statue.aggro_melee = 0.0f;
		const int sk = c.add_kind(statue);
		c.spawn(sk, {15.5f * T, 2.5f * T}, 10, 0, 1, false);
		const uint32_t id = c.spawn(ck, {15.5f * T, 4.5f * T}, 10, 0, 1, false);
		for (int s = 0; s < 20; s++) c.step(Crowd::FIXED_DT);
		CHECK(c.position(id).y > 4.6f * T && std::fabs(c.position(id).x - 15.5f * T) < 2.0f, "flees directly away");
		const uint32_t far = c.spawn(ck, {25.5f * T, 8.5f * T}, 10, 0, 1, false);
		for (int s = 0; s < 20; s++) c.step(Crowd::FIXED_DT);
		CHECK(std::fabs(c.position(far).x - 25.5f * T) < 1.0f, "no threat and no shelter: stays put");
	}
	{
		// Hostiles hunt civilian agents and the crowd applies the damage itself.
		Crowd c;
		const int ck = make_civ_map(c, 0.0f);
		CrowdKind hunter;
		hunter.name = "hunter";
		hunter.speed = 3.0f;
		hunter.civ_seek = 8.0f;
		const int hk = c.add_kind(hunter);
		const uint32_t civ = c.spawn(ck, {14.5f * T, 5.5f * T}, 25, 0, 1, false);
		const uint32_t h = c.spawn(hk, {9.5f * T, 5.5f * T}, 50, 10, 0.5f, false);
		bool hit = false;
		for (int s = 0; s < 600 && c.alive(civ); s++) {
			c.step(Crowd::FIXED_DT);
			for (const AttackEvent &a : c.attacks()) {
				if (a.on_agent && a.target == int64_t(civ) && a.agent_id == h) hit = true;
			}
			c.attacks().clear();
		}
		CHECK(hit, "hunter attacks the civilian agent (on_agent event)");
		CHECK(!c.alive(civ), "three hits of 10 kill a 25 hp civilian");
		CHECK(c.deaths().size() == 1 && c.deaths()[0].agent_id == civ && c.deaths()[0].kind == ck, "civilian death is reported");
		CHECK(c.alive(h), "the hunter lives on");
		// Script civilians nearer than agent civilians win.
		c.deaths().clear();
		const uint32_t civ2 = c.spawn(ck, {20.5f * T, 5.5f * T}, 25, 0, 1, false);
		CrowdTarget st;
		st.handle = 99;
		st.kind = TARGET_CIVILIAN;
		st.rect_pos = c.position(h) + Vec2(T, 0);
		c.set_targets({st});
		bool on_script = false, on_agent = false;
		for (int s = 0; s < 120; s++) {
			c.step(Crowd::FIXED_DT);
			for (const AttackEvent &a : c.attacks()) {
				on_script |= !a.on_agent && a.target == 99;
				on_agent |= a.on_agent;
			}
			c.attacks().clear();
		}
		CHECK(on_script && !on_agent && c.alive(civ2), "the nearer script civilian is chosen");
	}
	{
		// Queries skip civilians unless asked.
		Crowd c;
		const int ck = make_civ_map(c, 0.0f);
		const uint32_t id = c.spawn(ck, {14.5f * T, 5.5f * T}, 25, 0, 1, false);
		c.step(Crowd::FIXED_DT);
		CHECK(c.nearest({14.5f * T, 5.5f * T}, T) == Crowd::INVALID, "nearest skips civilians");
		CHECK(c.damage_radius({14.5f * T, 5.5f * T}, T, 100) == 0 && c.alive(id), "area damage spares civilians");
		c.set_queries_include_civilians(true);
		CHECK(c.nearest({14.5f * T, 5.5f * T}, T) == id, "nearest sees civilians when asked");
		CHECK(c.kind_of(id) == ck && c.kind_of(Crowd::INVALID) == -1, "kind_of");
		c.damage(id, 100);
		CHECK(!c.alive(id), "damage(id) always works");
	}
	{
		// Mixed crowds stay identical across thread counts and chunk orders.
		auto run = [](Crowd::ParallelFor pf) {
			Crowd c;
			c.seed(11);
			const int ck = make_civ_map(c);
			CrowdKind hunter;
			hunter.speed = 2.5f;
			hunter.civ_seek = 5.0f;
			hunter.hunt_civilians = 2.0f;
			const int hk = c.add_kind(hunter);
			if (pf) c.set_parallel(pf);
			Rng r(5);
			for (int k = 0; k < 2500; k++) {
				const bool civ = k % 3 == 0;
				c.spawn(civ ? ck : hk, {(2 + r.next_float() * 25) * T, r.next_float() * 10 * T}, civ ? 20 : 40, 6, 0.6f, false);
			}
			uint64_t h = 0;
			size_t saved = 0, dead = 0;
			for (int s = 0; s < 240; s++) {
				c.step(Crowd::FIXED_DT);
				saved += c.saved().size();
				dead += c.deaths().size();
				c.saved().clear();
				c.deaths().clear();
				c.attacks().clear();
				if (s % 40 == 0) h = h * 31 + c.checksum();
			}
			return std::make_tuple(h ^ c.checksum(), saved, dead);
		};
		const auto serial = run(nullptr);
		CHECK(std::get<1>(serial) > 0 && std::get<2>(serial) > 0, "the mixed battle saves and kills civilians");
		CHECK(run(thread_pool(4)) == serial, "civilians: 4 threads match serial");
		CHECK(run([](int count, const std::function<void(int)> &fn) { for (int c = count - 1; c >= 0; c--) fn(c); }) == serial,
				"civilians: reversed chunk order matches serial");
	}
}

int main() {
	test_threads_deterministic();
	test_advance_time();
	test_flow_field();
	test_field_options();
	test_walls();
	test_reach_goal_and_determinism();
	test_separation();
	test_damage_and_ids();
	test_segment();
	test_targeting();
	test_civilians();
	std::printf("\n%d checks, %d failed\n", checks, failures);
	return failures == 0 ? 0 : 1;
}
