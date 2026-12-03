// Cross-platform determinism test for the crowd core.
//
// Runs one scripted battle that touches every system (terrain, breakable walls
// and field rebuilds, soldiers, civilians, structures, ranged attackers, push
// zones, area effects, segment hits, recycling, deaths and respawns) and prints
// a state checksum every 150 steps. Every platform must print the same lines:
//
//   determinism                      print the checksums
//   determinism --check FILE         compare with FILE (exit 1 on any difference)
//
// The battle also runs with the per-agent work split across threads and in
// reversed chunk order; both must match the serial run exactly.
//
// The expected file, tests/determinism_expected.txt, was recorded on Linux x86-64;
// CI compares Linux, Windows (MSVC), macOS (Apple clang, arm64) and WebAssembly to it.
#include "crowd.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>
#ifndef __EMSCRIPTEN__
#include <thread>
#endif

using namespace current;

namespace {

constexpr int W = 96, H = 64;
constexpr float T = 16.0f;

// Small integer hash: the scenario must not depend on any platform RNG or libm.
uint32_t mix(uint32_t x) {
	x ^= x >> 16; x *= 0x7feb352du;
	x ^= x >> 15; x *= 0x846ca68bu;
	x ^= x >> 16;
	return x;
}

float unit(uint32_t a, uint32_t b) { return float(mix(a * 0x9e3779b9u ^ b) & 0xffffff) / float(0x1000000); }

// How the crowd's per-agent work is scheduled. Results must not depend on it.
enum class Mode { Serial, Reversed, Threads };

Crowd::ParallelFor scheduler(Mode m) {
	if (m == Mode::Reversed)  // every chunk, last first: catches order dependence
		return [](int n, const std::function<void(int)> &fn) { for (int i = n - 1; i >= 0; i--) fn(i); };
#ifndef __EMSCRIPTEN__
	if (m == Mode::Threads)
		return [](int n, const std::function<void(int)> &fn) {
			std::vector<std::thread> ts;  // four workers, chunks dealt round-robin
			for (int w = 0; w < 4; w++)
				ts.emplace_back([&, w] { for (int i = w; i < n; i += 4) fn(i); });
			for (auto &t : ts) t.join();
		};
#endif
	return nullptr;
}

std::string run(Mode mode) {
	Crowd c;
	c.set_parallel(scheduler(mode));
	c.seed(20261203);
	GridField &g = c.grid();
	g.resize(W, H, T);
	std::vector<uint8_t> blocked(W * H, 0);
	for (int y = 0; y < H; y++)
		for (int x = 12; x < W - 12; x++)
			if (mix(uint32_t(y * W + x)) % 100 < 9) blocked[y * W + x] = 1;
	g.set_blocked(blocked);
	std::vector<int64_t> walls(W * H, 0);
	std::vector<float> wall_hp(W * H, 0.0f);
	for (int y = 0; y < H; y++) {  // a full-height wall: the crowd has to break through
		const int i = y * W + 60;
		blocked[i] = 0;
		walls[i] = i + 1;
		wall_hp[i] = 90.0f;
	}
	g.set_blocked(blocked);
	g.set_walls(walls);
	std::vector<int32_t> goal;
	for (int y = 28; y < 36; y++)
		for (int x = W - 6; x < W - 2; x++) goal.push_back(y * W + x);
	g.set_goal(goal);
	c.set_goal_rect({(W - 6) * T, 28 * T}, {4 * T, 8 * T});
	g.rebuild();

	CrowdKind grunt; grunt.speed = 2.4f; grunt.radius = 0.32f;
	CrowdKind runner; runner.speed = 4.6f; runner.radius = 0.26f; runner.hunt_civilians = 9.0f;
	CrowdKind spitter; spitter.speed = 1.9f; spitter.radius = 0.36f; spitter.range = 5.0f;
	CrowdKind brute; brute.speed = 1.6f; brute.radius = 0.5f; brute.struct_seek = 6.0f;
	c.add_kind(grunt); c.add_kind(runner); c.add_kind(spitter); c.add_kind(brute);

	uint32_t spawned = 0;
	auto spawn_wave = [&](int n) {
		for (int k = 0; k < n; k++, spawned++) {
			const int kind = int(mix(spawned) % 4);
			const Vec2 p{(1.0f + unit(spawned, 1) * 9.0f) * T, (1.0f + unit(spawned, 2) * (H - 2)) * T};
			c.spawn(kind, p, 12.0f + float(kind) * 6.0f, 3.0f + float(kind), 0.7f + 0.1f * float(kind), spawned % 17 == 0);
		}
	};
	spawn_wave(2500);

	struct Unit { int64_t handle; uint8_t kind; Vec2 pos; float hp; };
	std::vector<Unit> units;
	for (int i = 0; i < 24; i++) units.push_back({1000000 + i, TARGET_SOLDIER, {(70.0f + (i % 4) * 2) * T, (10.0f + i * 2) * T}, 200.0f});
	for (int i = 0; i < 40; i++) units.push_back({2000000 + i, TARGET_CIVILIAN, {(30.0f + (i % 8) * 3) * T, (6.0f + (i / 8) * 11) * T}, 30.0f});
	for (int i = 0; i < 6; i++) units.push_back({3000000 + i, TARGET_STRUCTURE, {(40.0f + i * 6) * T, 50.0f * T}, 400.0f});

	std::ostringstream out;
	std::vector<uint32_t> ids;
	std::vector<SegmentHit> hits;
	uint64_t attacks = 0, deaths = 0, walls_broken = 0;
	for (int step = 1; step <= 1800; step++) {
		std::vector<CrowdTarget> targets;
		for (auto &u : units) {
			if (u.hp <= 0.0f) continue;
			CrowdTarget t;
			t.handle = u.handle;
			t.kind = TargetKind(u.kind);
			t.rect_pos = u.pos;
			t.rect_size = u.kind == TARGET_STRUCTURE ? Vec2(2 * T, 2 * T) : Vec2(0, 0);
			t.radius = u.kind == TARGET_SOLDIER ? 6.0f : 4.0f;
			targets.push_back(t);
		}
		for (int i = 0; i < W * H; i++) {
			if (walls[i] == 0) continue;
			CrowdTarget t;  // walls are structures the crowd can attack
			t.handle = walls[i];
			t.kind = TARGET_STRUCTURE;
			t.rect_pos = Vec2(float(i % W) * T, float(i / W) * T);
			t.rect_size = Vec2(T, T);
			t.radius = 2.0f;
			targets.push_back(t);
		}
		c.set_targets(targets);
		c.set_push_zones({72.0f * T, 32.0f * T, 3.0f * T});
		c.step(Crowd::FIXED_DT);

		bool rebuild = false;
		for (auto &a : c.attacks()) {
			attacks++;
			if (a.target <= 0) continue;
			if (a.target <= int64_t(W * H) && wall_hp[size_t(a.target - 1)] > 0.0f) {
				const size_t i = size_t(a.target - 1);
				wall_hp[i] -= a.damage;
				if (wall_hp[i] <= 0.0f) { walls[i] = 0; rebuild = true; walls_broken++; }
				continue;
			}
			for (auto &u : units)
				if (u.handle == a.target) u.hp -= a.damage;
		}
		c.attacks().clear();
		if (rebuild) { g.set_walls(walls); g.rebuild(); }

		// Soldiers fire: nearest target, piercing shots, and periodic area effects.
		for (size_t s = 0; s < 24; s++) {
			Unit &u = units[s];
			if (u.hp <= 0.0f || (step + int(s)) % 12) continue;
			const uint32_t id = c.nearest(u.pos, 9.0f * T);
			if (id == Crowd::INVALID) continue;
			const Vec2 to = c.position(id);
			c.query_segment(u.pos, to + (to - u.pos) * 0.5f, 3.0f, 3, hits);
			for (auto &h : hits) c.damage(h.id, 7.0f);
		}
		if (step % 240 == 0) {
			const Vec2 p{(30.0f + float(step % 7) * 6.0f) * T, (10.0f + float(step % 5) * 9.0f) * T};
			c.damage_radius(p, 4.0f * T, 25.0f);
			c.push_radius(p, 7.0f * T, 2.0f * T);
			c.slow_radius(p, 8.0f * T, 3.0f);
		}
		if (step % 300 == 150) c.set_recycle(true, {T, T}, {6 * T, (H - 2) * T});
		if (step % 300 == 0) c.set_recycle(false);
		deaths += c.deaths().size();
		c.deaths().clear();
		if (step % 60 == 0) spawn_wave(120);
		// Civilians walk east in a fixed pattern.
		for (size_t i = 24; i < 64; i++) units[i].pos.x += (i % 3 == 0) ? 0.25f : 0.0f;

		if (step % 150 == 0) {
			char line[160];
			std::snprintf(line, sizeof line, "step %4d agents %5zu checksum %016llx\n", step, c.count(),
				(unsigned long long)c.checksum());
			out << line;
		}
	}
	char tail[160];
	std::snprintf(tail, sizeof tail, "events attacks %llu deaths %llu walls_broken %llu\n", (unsigned long long)attacks,
		(unsigned long long)deaths, (unsigned long long)walls_broken);
	out << tail;
	return out.str();
}

} // namespace

int main(int argc, char **argv) {
	const std::string got = run(Mode::Serial);
	// Threaded stepping must give the same battle as serial stepping.
	for (Mode m : {Mode::Reversed, Mode::Threads}) {
#ifdef __EMSCRIPTEN__
		if (m == Mode::Threads) continue;
#endif
		const std::string other = run(m);
		if (other != got) {
			std::printf("determinism: %s scheduling DIFFERS from serial\n--- serial\n%s--- %s\n%s",
				m == Mode::Reversed ? "reversed" : "threaded", got.c_str(), m == Mode::Reversed ? "reversed" : "threaded", other.c_str());
			return 1;
		}
	}
	if (argc >= 3 && std::strcmp(argv[1], "--check") == 0) {
		std::ifstream f(argv[2]);
		std::stringstream want;
		want << f.rdbuf();
		std::string w = want.str();
		w.erase(std::remove(w.begin(), w.end(), '\r'), w.end());
		if (got == w) {
			std::printf("determinism: identical to %s\n", argv[2]);
			return 0;
		}
		std::printf("determinism: DIFFERS from %s\n--- expected\n%s--- got\n%s", argv[2], w.c_str(), got.c_str());
		return 1;
	}
	std::fputs(got.c_str(), stdout);
	return 0;
}
