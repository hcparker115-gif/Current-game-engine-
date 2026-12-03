// Deterministic randomness and fixed-step time: identical on every platform.
//
//   Rng          PCG32 (O'Neill 2014). The default for new code: small state,
//                good statistics, cheap to save and restore.
//   Mulberry32   The generator many JavaScript games use. For ports that must
//                reproduce a JS original draw for draw (Sentinel Rise does).
//   hash32/hash  Stateless hashes: "random" values that depend only on their
//                inputs, so parallel code gets the same values on any thread.
//   FixedStep    Turns variable frame time into whole fixed steps.
//
// Never use rand(), std::random_device or the std:: distributions in simulation
// code: their output is implementation-defined. See docs/determinism.md.
#pragma once

#include <cmath>
#include <cstdint>

namespace current {

// PCG32 (XSH RR 64/32). seed() selects the start, stream() one of 2^63 sequences.
struct Rng {
	uint64_t state = 0x853c49e6748fea9bull;
	uint64_t inc = 0xda3e39cb94b95bdbull;

	Rng() = default;
	explicit Rng(uint64_t seed, uint64_t stream = 0) { this->seed(seed, stream); }

	void seed(uint64_t s, uint64_t stream = 0) {
		state = 0;
		inc = (stream << 1u) | 1u;
		next_u32();
		state += s;
		next_u32();
	}
	uint32_t next_u32() {
		const uint64_t old = state;
		state = old * 6364136223846793005ull + inc;
		const uint32_t xorshifted = uint32_t(((old >> 18u) ^ old) >> 27u);
		const uint32_t rot = uint32_t(old >> 59u);
		return (xorshifted >> rot) | (xorshifted << ((~rot + 1u) & 31u));
	}
	// Uniform in [0, 1) with 53 random bits.
	double next_double() {
		const uint64_t a = next_u32() >> 5, b = next_u32() >> 6;
		return double(a * 67108864ull + b) * (1.0 / 9007199254740992.0);
	}
	// Uniform in [0, 1) with 24 random bits.
	float next_float() { return float(next_u32() >> 8) * (1.0f / 16777216.0f); }
	// Uniform integer in [0, n), without modulo bias (Lemire's method). n = 0 gives 0.
	uint32_t below(uint32_t n) {
		if (n == 0) return 0;
		uint64_t m = uint64_t(next_u32()) * n;
		uint32_t l = uint32_t(m);
		if (l < n) {
			const uint32_t t = (0u - n) % n;
			while (l < t) {
				m = uint64_t(next_u32()) * n;
				l = uint32_t(m);
			}
		}
		return uint32_t(m >> 32);
	}
	// Uniform integer in [lo, hi], inclusive. Swaps the bounds if needed.
	int64_t range(int64_t lo, int64_t hi) {
		if (hi < lo) { const int64_t t = lo; lo = hi; hi = t; }
		const uint64_t span = uint64_t(hi) - uint64_t(lo);
		if (span >= 0xffffffffull) {  // wider than 32 bits: combine two draws
			const uint64_t r = (uint64_t(next_u32()) << 32) | next_u32();
			return span == ~0ull ? int64_t(uint64_t(lo) + r) : int64_t(uint64_t(lo) + r % (span + 1));
		}
		return lo + int64_t(below(uint32_t(span + 1)));
	}
	// Advances the generator by `delta` steps in O(log delta) (Brown 1994).
	void advance(uint64_t delta) {
		uint64_t cur_mult = 6364136223846793005ull, cur_plus = inc, acc_mult = 1, acc_plus = 0;
		while (delta > 0) {
			if (delta & 1) {
				acc_mult *= cur_mult;
				acc_plus = acc_plus * cur_mult + cur_plus;
			}
			cur_plus = (cur_mult + 1) * cur_plus;
			cur_mult *= cur_mult;
			delta /= 2;
		}
		state = acc_mult * state + acc_plus;
	}
};

// Mulberry32: the 32-bit generator common in JavaScript games, matched exactly
// (including the `seed >>> 0 || 1` seeding convention).
struct Mulberry32 {
	uint32_t t = 1;
	Mulberry32() = default;
	explicit Mulberry32(double seed) {
		const double m = std::fmod(std::trunc(seed), 4294967296.0);
		const uint32_t s = uint32_t(int64_t(m < 0 ? m + 4294967296.0 : m));
		t = s ? s : 1;
	}
	double operator()() { return next(); }
	double next() {
		t = t + 1831565813u;
		uint32_t i = t;
		i = uint32_t(int32_t(i ^ (i >> 15)) * int64_t(int32_t(i | 1)));
		i ^= i + uint32_t(int32_t(i ^ (i >> 7)) * int64_t(int32_t(i | 61)));
		return double(i ^ (i >> 14)) / 4294967296.0;
	}
};

// Stateless hashes (lowbias32 by Chris Wellons; splitmix64 finaliser).
inline uint32_t hash32(uint32_t x) {
	x ^= x >> 16; x *= 0x7feb352du;
	x ^= x >> 15; x *= 0x846ca68bu;
	x ^= x >> 16;
	return x;
}
inline uint64_t hash64(uint64_t x) {
	x += 0x9e3779b97f4a7c15ull;
	x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
	x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
	return x ^ (x >> 31);
}
// A value in [0, 1) that depends only on (a, b, c): e.g. (seed, agent id, step).
inline double hash01(uint64_t a, uint64_t b = 0, uint64_t c = 0) {
	const uint64_t h = hash64(a ^ hash64(b ^ hash64(c)));
	return double(h >> 11) * (1.0 / 9007199254740992.0);
}

// Fixed timestep: advance(frame_delta) returns how many steps of `dt` to run.
// Leftover time carries to the next frame. At most `max_steps` per call; time
// beyond that is dropped and counted, so a stall can't snowball into a death spiral.
struct FixedStep {
	double dt = 1.0 / 60.0;
	int max_steps = 8;
	double carry = 0.0;
	double dropped = 0.0;

	explicit FixedStep(double step = 1.0 / 60.0, int max = 8) : dt(step), max_steps(max) {}
	int advance(double delta) {
		if (!(delta > 0.0)) return 0;  // also rejects NaN
		carry += delta;
		int n = 0;
		while (carry >= dt && n < max_steps) {
			carry -= dt;
			n++;
		}
		if (carry >= dt) {
			dropped += carry;
			carry = 0.0;
		}
		return n;
	}
	// How far between the last step and the next one, in [0, 1): for interpolating drawing.
	double alpha() const { return carry / dt; }
};

} // namespace current
