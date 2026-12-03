// Golden tests: prove a simulation still produces exactly what it did before
// (or what a reference implementation produced), and say where it first went
// wrong when it doesn't.
//
// A run records checkpoints: (step, label, hash of the state, optional note).
// Saved once as a "golden" file, later runs are compared against it entry by
// entry. Notes (counts, positions) are shown in the report but not compared;
// the hash is the truth.
//
//   Hash h;  h.f64(x).f64(y).i64(id);         // hash whatever state matters
//   trace.checkpoint(step, "units", h.value(), "alive=42");
//
//   int main(int argc, char **argv) { return golden::run_cli(argc, argv, run_my_sim); }
//     my_test                  print the trace
//     my_test --record FILE    write it as the new golden file
//     my_test --check FILE     compare with FILE; exit 1 and report the first divergence
//
// Godot games get the same thing in GDScript through the GoldenTrace class.
#pragma once

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <functional>
#include <sstream>
#include <string>
#include <vector>

namespace current::golden {

// FNV-1a 64 over canonical bytes. Every NaN hashes the same (payloads are not
// portable); -0.0 and 0.0 stay distinct, as they can lead to different results.
struct Hash {
	uint64_t h = 0xcbf29ce484222325ull;

	Hash &bytes(const void *data, size_t n) {
		const uint8_t *p = static_cast<const uint8_t *>(data);
		for (size_t i = 0; i < n; i++) {
			h ^= p[i];
			h *= 0x100000001b3ull;
		}
		return *this;
	}
	Hash &u64(uint64_t v) {
		uint8_t b[8];
		for (int i = 0; i < 8; i++) b[i] = uint8_t(v >> (8 * i));  // little-endian on every host
		return bytes(b, 8);
	}
	Hash &i64(int64_t v) { return u64(uint64_t(v)); }
	Hash &f64(double v) {
		uint64_t b = 0x7ff8000000000000ull;
		if (!std::isnan(v)) std::memcpy(&b, &v, 8);
		return u64(b);
	}
	Hash &f32(float v) { return f64(double(v)); }  // exact: every float is a double
	Hash &str(const std::string &s) { u64(s.size()); return bytes(s.data(), s.size()); }
	uint64_t value() const { return h; }
};

struct Entry {
	int64_t step = 0;
	std::string label;
	uint64_t hash = 0;
	std::string note;
};

inline std::string hex(uint64_t v) {
	char o[17];
	std::snprintf(o, sizeof o, "%016llx", (unsigned long long)v);
	return o;
}

// One line per checkpoint: "<step> <label> <hash>[ <note>]". Labels have no spaces.
class Trace {
public:
	std::vector<Entry> entries;

	void checkpoint(int64_t step, std::string label, uint64_t hash, std::string note = "") {
		for (char &c : label)
			if (c == ' ' || c == '\t' || c == '\n' || c == '\r') c = '_';
		for (char &c : note)
			if (c == '\n' || c == '\r') c = ' ';
		entries.push_back({step, std::move(label), hash, std::move(note)});
	}
	std::string text() const {
		std::string o;
		for (const Entry &e : entries) o += line(e) + "\n";
		return o;
	}
	static std::string line(const Entry &e) {
		return std::to_string(e.step) + " " + e.label + " " + hex(e.hash) + (e.note.empty() ? "" : " " + e.note);
	}
	// Parses text written by text(). Blank lines and lines starting with '#' are skipped.
	static bool parse(const std::string &text, Trace &out, std::string *error = nullptr) {
		out.entries.clear();
		std::istringstream in(text);
		std::string ln;
		int n = 0;
		while (std::getline(in, ln)) {
			n++;
			if (!ln.empty() && ln.back() == '\r') ln.pop_back();
			if (ln.empty() || ln[0] == '#') continue;
			std::istringstream f(ln);
			Entry e;
			std::string h;
			if (!(f >> e.step >> e.label >> h) || h.size() != 16 || h.find_first_not_of("0123456789abcdef") != std::string::npos) {
				if (error) *error = "line " + std::to_string(n) + " is not \"<step> <label> <16 hex digits> [note]\": " + ln;
				return false;
			}
			e.hash = std::stoull(h, nullptr, 16);
			std::getline(f >> std::ws, e.note);
			out.entries.push_back(std::move(e));
		}
		return true;
	}
	bool save(const std::string &path) const {
		std::ofstream f(path, std::ios::binary);
		f << text();
		return bool(f);
	}
	static bool load(const std::string &path, Trace &out, std::string *error = nullptr) {
		std::ifstream f(path, std::ios::binary);
		if (!f) {
			if (error) *error = "cannot open " + path;
			return false;
		}
		std::stringstream s;
		s << f.rdbuf();
		return parse(s.str(), out, error);
	}
};

struct Diff {
	bool ok = false;
	size_t matched = 0;   // entries identical before the first difference (all of them when ok)
	size_t expected = 0;  // entries in the golden trace
	size_t got = 0;       // entries in this run
	std::string message;  // human-readable report; empty when ok
};

// Compares entry by entry and reports the first divergence with the last
// checkpoint that still matched, which is where to start looking.
inline Diff compare(const Trace &want, const Trace &got) {
	Diff d;
	d.expected = want.entries.size();
	d.got = got.entries.size();
	const size_t n = std::min(d.expected, d.got);
	size_t i = 0;
	for (; i < n; i++) {
		const Entry &a = want.entries[i], &b = got.entries[i];
		if (a.step != b.step || a.label != b.label || a.hash != b.hash) break;
	}
	d.matched = i;
	if (i == n && d.expected == d.got) {
		d.ok = true;
		return d;
	}
	std::string m;
	if (i < n) {
		m = "first divergence at checkpoint " + std::to_string(i + 1) + " of " + std::to_string(d.expected) + "\n";
		m += "  expected: " + Trace::line(want.entries[i]) + "\n";
		m += "  got:      " + Trace::line(got.entries[i]) + "\n";
	} else if (d.got < d.expected) {
		m = "run ended early: " + std::to_string(d.got) + " of " + std::to_string(d.expected) + " checkpoints\n";
		m += "  next expected: " + Trace::line(want.entries[i]) + "\n";
	} else {
		m = "run has " + std::to_string(d.got - d.expected) + " more checkpoints than expected\n";
		m += "  first extra: " + Trace::line(got.entries[i]) + "\n";
	}
	m += i > 0 ? "  last match: " + Trace::line(want.entries[i - 1]) + "\n" : "  nothing matched\n";
	d.message = m;
	return d;
}

// Standard command line for a golden test binary (see the top of this file).
inline int run_cli(int argc, char **argv, const std::function<Trace()> &run) {
	const std::string mode = argc >= 2 ? argv[1] : "";
	if ((mode == "--record" || mode == "--check") && argc < 3) {
		std::fprintf(stderr, "usage: %s [--record FILE | --check FILE]\n", argv[0]);
		return 2;
	}
	const Trace got = run();
	if (mode == "--record") {
		if (!got.save(argv[2])) {
			std::fprintf(stderr, "cannot write %s\n", argv[2]);
			return 2;
		}
		std::printf("recorded %zu checkpoints to %s\n", got.entries.size(), argv[2]);
		return 0;
	}
	if (mode == "--check") {
		Trace want;
		std::string err;
		if (!Trace::load(argv[2], want, &err)) {
			std::fprintf(stderr, "%s\n", err.c_str());
			return 2;
		}
		const Diff d = compare(want, got);
		if (d.ok) {
			std::printf("golden: %zu/%zu checkpoints identical to %s\n", d.matched, d.expected, argv[2]);
			return 0;
		}
		std::printf("golden: DIFFERS from %s\n%s", argv[2], d.message.c_str());
		return 1;
	}
	std::fputs(got.text().c_str(), stdout);
	return 0;
}

} // namespace current::golden
