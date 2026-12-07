// Crowd stress: what the unit tests are too small to find. Run nightly (.github/workflows/nightly.yml);
// each part prints its numbers and fails the run when a promise breaks.
//
//   build: g++ -O2 -std=c++17 -ffp-contract=off -pthread -Isrc/core tests/stress.cpp src/core/*.cpp -o build/stress
//   run:   build/stress [churn|stack|det|cap|scale|all] [--quick]
//
//   churn  1M spawns / 900k kills over 20k steps: live ids unique, count() exact, a stale id never alive again
//   stack  thousands of agents spawned on one point: each step stays bounded (was quadratic)
//   det    a long battle (damage, pushes, a background field rebuild) on 1, 3 and 4 threads: identical checksums
//   cap    spawn() refuses past the index limit instead of overflowing ids
//   scale  step time at 50k..400k agents, 1 and 4 threads (numbers only, for the trend)
#include "crowd.h"
#include "drandom.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <functional>
#include <memory>
#include <set>
#include <thread>
#include <vector>

using namespace current;
using clk = std::chrono::steady_clock;

namespace {

int failures = 0;
bool quick = false;

void expect(bool ok, const char *what) {
	std::printf("  %s %s\n", ok ? "ok  " : "FAIL", what);
	if (!ok) failures++;
}

double ms_since(clk::time_point a) { return std::chrono::duration<double, std::milli>(clk::now() - a).count(); }

void use_threads(Crowd &c, int n) {
	if (n <= 1) return;
	c.set_parallel([n](int count, const std::function<void(int)> &fn) {
		std::atomic<int> next{0};
		std::vector<std::thread> ts;
		for (int t = 0; t < n; t++) ts.emplace_back([&] { for (int k; (k = next.fetch_add(1)) < count;) fn(k); });
		for (auto &t : ts) t.join();
	});
}

// An open S x S world with 10% scattered terrain, a goal on the west edge, recycling on the
// east edge, soldiers to fight, a shelter in the middle, and a civilian kind.
std::unique_ptr<Crowd> world(int S, int threads) {
	auto c = std::make_unique<Crowd>();
	c->seed(3);
	use_threads(*c, threads);
	GridField &g = c->grid();
	g.resize(S, S, 16);
	Rng r;
	r.seed(5);
	std::vector<uint8_t> b(size_t(S) * S, 0);
	for (int i = 0; i < S * S; i++)
		if (i % S > 4 && r.below(100) < 10) b[i] = 1;
	g.set_blocked(b);
	std::vector<int32_t> goal;
	for (int y = S / 2 - 2; y < S / 2 + 2; y++) goal.push_back(y * S + 1);
	g.set_goal(goal);
	g.rebuild();
	c->set_goal_rect({16, (S / 2 - 2) * 16.f}, {16, 64});
	c->set_recycle(true, {(S - 6) * 16.f, 16}, {80, (S - 2) * 16.f});
	CrowdKind k;
	k.speed = 2.f;
	k.radius = 0.3f;
	k.hunt_civilians = 5;
	c->add_kind(k);
	CrowdKind cv;
	cv.civilian = true;
	cv.radius = 0.28f;
	c->add_kind(cv);
	c->set_shelters({(S / 2) * S + S / 2});
	c->rebuild_shelters();
	std::vector<CrowdTarget> t;
	for (int s = 0; s < 40; s++) t.push_back({int64_t(s + 1), TARGET_SOLDIER, {(10 + s) * 16.f, (S / 2) * 16.f}, {0, 0}, 13});
	c->set_targets(t);
	return c;
}

// n agents on reachable cells; every fifth one a civilian when civ.
void fill(Crowd &c, int n, int S, bool civ) {
	Rng r;
	r.seed(9);
	const GridField &g = c.grid();
	for (int placed = 0; placed < n;) {
		const int i = (1 + int(r.below(S - 2))) * S + 6 + int(r.below(S - 8));
		if (g.distance(i) >= GridField::UNREACHABLE) continue;
		c.spawn(civ && placed % 5 == 0 ? 1 : 0, g.center_of(i), 20, 3, 1, false);
		placed++;
	}
}

void step_clear(Crowd &c) {
	c.step(Crowd::FIXED_DT);
	c.attacks().clear();
	c.deaths().clear();
	c.saved().clear();
}

void churn() {
	std::printf("churn\n");
	auto c = world(128, 4);
	Rng r;
	r.seed(77);
	std::vector<uint32_t> live;
	std::set<uint32_t> ever_dead;
	const int steps = quick ? 4000 : 20000;
	size_t dup = 0, miscount = 0, reborn = 0;
	for (int s = 0; s < steps; s++) {
		for (int k = 0; k < 50; k++) {
			const uint32_t id = c->spawn(0, {float(200 + r.below(1500)), float(200 + r.below(1500))}, 5, 1, 1, false);
			if (id == Crowd::INVALID) continue;
			if (ever_dead.count(id)) reborn++;
			live.push_back(id);
		}
		for (int k = 0; k < 45 && !live.empty(); k++) {
			const size_t j = r.below(uint32_t(live.size()));
			c->damage(live[j], 100);
			ever_dead.insert(live[j]);
			live[j] = live.back();
			live.pop_back();
		}
		step_clear(*c);
		live.erase(std::remove_if(live.begin(), live.end(), [&](uint32_t id) {
			if (c->alive(id)) return false;
			ever_dead.insert(id);
			return true;
		}), live.end());
		if (s % 1000 == 999) {
			if (std::set<uint32_t>(live.begin(), live.end()).size() != live.size()) dup++;
			if (live.size() != c->count()) miscount++;
		}
	}
	std::printf("  %d steps, %zu alive, %zu distinct dead ids\n", steps, c->count(), ever_dead.size());
	expect(dup == 0, "live ids are unique");
	expect(miscount == 0, "count() matches the ids alive");
	expect(reborn == 0, "a dead id is never handed out again");

	// one slot reused far past the 12-bit generation
	auto d = world(32, 1);
	const uint32_t first = d->spawn(0, {200, 200}, 1, 1, 1, false);
	d->clear();
	bool back = false;
	for (int i = 0; i < 10000; i++) {
		if (d->spawn(0, {200, 200}, 1, 1, 1, false) == first) back = true;
		d->clear();
	}
	expect(!back, "10000 reuses of one slot never repeat its first id");
}

void stack() {
	std::printf("stack\n");
	for (int n : {4000, 16000, quick ? 16000 : 64000}) {
		auto c = world(256, 4);
		for (int i = 0; i < n; i++) c->spawn(0, {2000, 2000}, 1e9f, 1, 1, false);
		double worst = 0;
		for (int s = 0; s < 30; s++) {
			const auto t0 = clk::now();
			step_clear(*c);
			worst = std::max(worst, ms_since(t0));
		}
		char buf[128];
		std::snprintf(buf, sizeof buf, "%d agents on one point: worst step %.1f ms (limit %d ms)", n, worst, n / 100);
		expect(worst < n / 100, buf);  // ~0.1-0.3 us per agent; it was 30 us per agent at 16k
	}
}

void det() {
	std::printf("det\n");
	const int S = 200, N = quick ? 8000 : 30000, STEPS = quick ? 1500 : 6000;
	const int threads[3] = {1, 4, 3};
	std::vector<uint64_t> sums[3];
	for (int v = 0; v < 3; v++) {
		auto c = world(S, threads[v]);
		fill(*c, N, S, true);
		const auto t0 = clk::now();
		for (int s = 0; s < STEPS; s++) {
			c->step(Crowd::FIXED_DT);
			if (s % 500 == 0) {
				c->damage_radius({float(100 + s % 1500), 1600}, 60, 5);
				c->push_radius({1600, 1600}, 80, 20);
			}
			if (s == STEPS / 2) c->rebuild_fields_later(30);
			c->attacks().clear();
			c->deaths().clear();
			c->saved().clear();
			if (s % 250 == 249) sums[v].push_back(c->checksum());
		}
		std::printf("  %d threads: %d steps x %d agents in %.1f s, %zu left, checksum %016llx\n", threads[v], STEPS, N,
				ms_since(t0) / 1000, c->count(), (unsigned long long)sums[v].back());
	}
	expect(sums[0] == sums[1] && sums[0] == sums[2], "every checkpoint identical on 1, 3 and 4 threads");
}

void cap() {
	std::printf("cap\n");
	auto c = world(64, 1);
	size_t ok = 0;
	uint32_t last = 0;
	const size_t tries = (size_t(1) << 20) + 10;
	for (size_t i = 0; i < tries; i++) {
		const uint32_t id = c->spawn(0, {500, 500}, 1, 1, 1, false);
		if (id != Crowd::INVALID) {
			ok++;
			last = id;
		}
	}
	std::printf("  %zu of %zu spawned, last id %08x\n", ok, tries, last);
	expect(ok == (size_t(1) << 20) - 1, "spawn() stops at the index limit");
	expect(last != Crowd::INVALID && c->alive(last), "the last id is valid and alive");
}

void scale() {
	std::printf("scale (numbers only)\n");
	for (int n : {50000, 100000, 200000, 400000}) {
		if (quick && n > 100000) break;
		for (int th : {1, 4}) {
			auto c = world(512, th);
			fill(*c, n, 512, true);
			for (int s = 0; s < 5; s++) step_clear(*c);
			const int steps = n >= 200000 ? 30 : 60;
			const auto t0 = clk::now();
			for (int s = 0; s < steps; s++) step_clear(*c);
			std::printf("  %6d agents, %d thread%s: %7.2f ms per step\n", n, th, th > 1 ? "s" : " ", ms_since(t0) / steps);
			std::fflush(stdout);
		}
	}
}

} // namespace

int main(int argc, char **argv) {
	std::string what = "all";
	for (int i = 1; i < argc; i++) {
		if (!std::strcmp(argv[i], "--quick")) quick = true;
		else what = argv[i];
	}
	const bool all = what == "all";
	if (all || what == "churn") churn();
	if (all || what == "stack") stack();
	if (all || what == "det") det();
	if (all || what == "cap") cap();
	if (all || what == "scale") scale();
	std::printf("%s\n", failures ? "STRESS FAILED" : "STRESS OK");
	return failures ? 1 : 0;
}
