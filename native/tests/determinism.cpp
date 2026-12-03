// Cross-platform determinism test for the crowd core.
//
// Runs one scripted battle that touches every system (terrain, breakable walls
// and field rebuilds, soldiers, civilians, structures, ranged attackers, push
// zones, area effects, segment hits, recycling, deaths and respawns) and prints
// a state checksum every 150 steps. Every platform must print the same lines:
//
//   determinism                      print the checkpoints
//   determinism --check FILE         compare with FILE (exit 1 and report the first difference)
//   determinism --record FILE        write a new expected file (only when results change on purpose)
//
// A second battle adds civilian agents: fleeing, sheltering and being hunted.
//
// The battle also runs with the per-agent work split across threads and in
// reversed chunk order; both must match the serial run exactly.
//
// The expected file, tests/determinism_expected.txt, was recorded on Linux x86-64;
// CI compares Linux, Windows (MSVC), macOS (Apple clang, arm64) and WebAssembly to it.
#include "crowd.h"
#include "golden.h"

#include <cstdio>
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

// Second battle: civilian agents flee hostiles toward two shelters, hostiles
// hunt them, a wall in their way is broken mid-run and both fields rebuilt.
void civilian_battle(Mode mode, golden::Trace &out) {
	constexpr int CW = 80, CH = 48;
	Crowd c;
	c.set_parallel(scheduler(mode));
	c.seed(77);
	GridField &g = c.grid();
	g.resize(CW, CH, T);
	std::vector<uint8_t> blocked(CW * CH, 0);
	for (int y = 0; y < CH; y++)
		for (int x = 8; x < CW - 8; x++)
			if (mix(uint32_t(y * CW + x) + 5u) % 100 < 7) blocked[y * CW + x] = 1;
	std::vector<int64_t> walls(CW * CH, 0);
	for (int y = 0; y < CH; y++) {  // a wall with two gaps between the civilians and the east shelter
		const int i = y * CW + 56;
		blocked[i] = 0;
		if (y != 10 && y != 37) walls[i] = 500 + y;
	}
	g.set_blocked(blocked);
	g.set_walls(walls);
	std::vector<int32_t> goal, shelters;
	for (int y = 20; y < 28; y++) goal.push_back(y * CW + CW - 2);
	for (int y = 2; y < 6; y++)
		for (int x = 74; x < 78; x++) shelters.push_back(y * CW + x);
	for (int y = 42; y < 46; y++)
		for (int x = 30; x < 34; x++) shelters.push_back(y * CW + x);
	for (int32_t s : shelters) blocked[s] = 0;
	g.set_blocked(blocked);
	g.set_goal(goal);
	c.set_goal_rect({(CW - 2) * T, 20 * T}, {2 * T, 8 * T});
	c.set_shelters(shelters);
	c.rebuild_fields();

	CrowdKind grunt; grunt.speed = 2.4f; grunt.civ_seek = 5.0f;
	CrowdKind hunter; hunter.speed = 3.8f; hunter.radius = 0.26f; hunter.hunt_civilians = 8.0f;
	CrowdKind spitter; spitter.speed = 1.9f; spitter.range = 4.0f; spitter.civ_seek = 6.0f;
	CrowdKind walker; walker.civilian = true; walker.speed = 1.8f; walker.flee_radius = 5.0f;
	CrowdKind runner; runner.civilian = true; runner.speed = 2.6f; runner.radius = 0.25f; runner.flee_speed = 1.3f;
	c.add_kind(grunt); c.add_kind(hunter); c.add_kind(spitter);
	const int civ0 = c.add_kind(walker);
	c.add_kind(runner);

	uint32_t n = 0;
	auto wave = [&](int hostiles, int civilians) {
		for (int k = 0; k < hostiles; k++, n++) {
			const int kind = int(mix(n + 9000) % 3);
			c.spawn(kind, {(1.0f + unit(n, 3) * 7.0f) * T, (1.0f + unit(n, 4) * (CH - 2)) * T}, 15.0f + 5.0f * float(kind), 4.0f, 0.8f, false);
		}
		for (int k = 0; k < civilians; k++, n++) {
			const Vec2 p{(24.0f + unit(n, 5) * 28.0f) * T, (2.0f + unit(n, 6) * (CH - 4)) * T};
			if (!g.solid_at(p)) c.spawn(civ0 + int(n % 2), p, 20.0f, 0.0f, 1.0f, false);
		}
	};
	wave(1200, 900);

	uint64_t on_agent = 0, other = 0, deaths = 0, saved = 0;
	golden::Hash events;
	for (int step = 1; step <= 900; step++) {
		std::vector<CrowdTarget> targets;
		for (int i = 0; i < 8; i++) {  // a soldier line that the hostiles also fight
			CrowdTarget t;
			t.handle = 7000 + i;
			t.rect_pos = {40.0f * T, (6.0f + i * 5.0f) * T};
			t.radius = 6.0f;
			targets.push_back(t);
		}
		c.set_targets(targets);
		c.step(Crowd::FIXED_DT);
		for (const AttackEvent &a : c.attacks()) (a.on_agent ? on_agent : other)++;
		c.attacks().clear();
		for (const DeathEvent &d : c.deaths()) events.u64(d.agent_id).f32(d.pos.x).f32(d.pos.y);
		for (const SavedEvent &s : c.saved()) events.u64(s.agent_id).u64(s.kind).f32(s.pos.x).f32(s.pos.y);
		deaths += c.deaths().size();
		saved += c.saved().size();
		c.deaths().clear();
		c.saved().clear();
		if (step == 300) {  // the soldiers blow the wall: both fields change
			for (int y = 0; y < CH; y++) walls[y * CW + 56] = 0;
			g.set_walls(walls);
			c.rebuild_fields();
		}
		if (step % 200 == 0) {
			c.damage_radius({30.0f * T, 24.0f * T}, 6.0f * T, 30.0f);  // spares civilians
			c.push_radius({30.0f * T, 24.0f * T}, 8.0f * T, 1.5f * T);
		}
		if (step % 150 == 0) wave(150, 60);
		if (step % 150 == 0) out.checkpoint(step, "civilians", c.checksum(), "agents=" + std::to_string(c.count()));
	}
	out.checkpoint(900, "civilian_events", events.u64(on_agent).u64(other).u64(deaths).u64(saved).value(),
		"hits_on_civilians=" + std::to_string(on_agent) + " other_attacks=" + std::to_string(other) +
		" deaths=" + std::to_string(deaths) + " saved=" + std::to_string(saved));
}

golden::Trace run(Mode mode) {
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

	golden::Trace out;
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

		if (step % 150 == 0) out.checkpoint(step, "crowd", c.checksum(), "agents=" + std::to_string(c.count()));
	}
	out.checkpoint(1800, "events", golden::Hash().u64(attacks).u64(deaths).u64(walls_broken).value(),
		"attacks=" + std::to_string(attacks) + " deaths=" + std::to_string(deaths) + " walls_broken=" + std::to_string(walls_broken));
	civilian_battle(mode, out);
	return out;
}

} // namespace

int main(int argc, char **argv) {
	const golden::Trace serial = run(Mode::Serial);
	// Threaded stepping must give the same battle as serial stepping.
	for (Mode m : {Mode::Reversed, Mode::Threads}) {
#ifdef __EMSCRIPTEN__
		if (m == Mode::Threads) continue;
#endif
		const golden::Diff d = golden::compare(serial, run(m));
		if (!d.ok) {
			std::printf("determinism: %s scheduling DIFFERS from serial\n%s", m == Mode::Reversed ? "reversed" : "threaded",
				d.message.c_str());
			return 1;
		}
	}
	return golden::run_cli(argc, argv, [&] { return serial; });
}
