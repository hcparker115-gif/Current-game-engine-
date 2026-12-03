// Unit tests for the engine-free crowd core. Build: see SConstruct `tests` target
// or: g++ -std=c++17 -O2 -Isrc/core tests/test_crowd.cpp src/core/*.cpp
#include "crowd.h"

#include <cmath>
#include <cstdio>
#include <set>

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

int main() {
	test_threads_deterministic();
	test_advance_time();
	test_flow_field();
	test_walls();
	test_reach_goal_and_determinism();
	test_separation();
	test_damage_and_ids();
	test_segment();
	test_targeting();
	std::printf("\n%d checks, %d failed\n", checks, failures);
	return failures == 0 ? 0 : 1;
}
