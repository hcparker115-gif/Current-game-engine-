// Benchmarks that a CI gate can compare between commits.
//
//   perf::Suite s("crowd");
//   s.add("step/agents=1000", [](perf::Run &r) {
//       World w = make_world(1000);          // setup is not timed
//       r.items(1000);                        // optional: also report ns per item
//       r.warmup(60, [&] { w.step(); });
//       r.measure(300, [&] { w.step(); });    // each call timed on its own
//   });
//   int main(int argc, char **argv) { return perf::run_cli(argc, argv, s); }
//
//   bench                    human-readable table
//   bench --json             one JSON object per case (what tools/perf_gate.py reads)
//   bench --filter TEXT      only cases whose name contains TEXT
//   bench --quick            a fifth of the samples, for smoke runs
//
// Times are wall-clock milliseconds on a steady clock. p50 is the number to
// compare: it ignores the occasional stall that makes the mean noisy.
#pragma once

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <functional>
#include <string>
#include <utility>
#include <vector>

namespace current::perf {

struct Stats {
	int samples = 0;
	double mean = 0, p50 = 0, p95 = 0, min = 0, max = 0;  // milliseconds per sample
};

inline Stats summarize(std::vector<double> ms) {
	Stats s;
	if (ms.empty()) return s;
	std::sort(ms.begin(), ms.end());
	s.samples = int(ms.size());
	for (double v : ms) s.mean += v;
	s.mean /= ms.size();
	auto at = [&](double q) { return ms[std::min(ms.size() - 1, size_t(q * (ms.size() - 1) + 0.5))]; };
	s.p50 = at(0.50);
	s.p95 = at(0.95);
	s.min = ms.front();
	s.max = ms.back();
	return s;
}

class Run {
public:
	explicit Run(double scale = 1.0) : scale_(scale) {}

	// Number of things each sample processes (agents, cells), for ns/item.
	void items(long long n) { items_ = n; }
	void warmup(int n, const std::function<void()> &fn) {
		for (int i = 0; i < scaled(n); i++) fn();
	}
	void measure(int n, const std::function<void()> &fn) {
		const int k = scaled(n);
		ms_.reserve(ms_.size() + k);
		for (int i = 0; i < k; i++) {
			auto t0 = std::chrono::steady_clock::now();
			fn();
			ms_.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count());
		}
	}
	const std::vector<double> &samples() const { return ms_; }
	long long item_count() const { return items_; }

private:
	int scaled(int n) const { return std::max(1, int(n * scale_)); }
	double scale_;
	long long items_ = 0;
	std::vector<double> ms_;
};

struct Case {
	std::string name;
	std::function<void(Run &)> body;
};

class Suite {
public:
	explicit Suite(std::string name) : name(std::move(name)) {}
	Suite &add(std::string case_name, std::function<void(Run &)> body) {
		cases.push_back({std::move(case_name), std::move(body)});
		return *this;
	}
	std::string name;
	std::vector<Case> cases;
};

struct Result {
	std::string suite, name;
	Stats stats;
	long long items = 0;
};

inline std::string json_escape(const std::string &s) {
	std::string o;
	for (char c : s) {
		if (c == '"' || c == '\\') o += '\\';
		if (static_cast<unsigned char>(c) < 0x20) continue;
		o += c;
	}
	return o;
}

inline std::string to_json(const Result &r) {
	char b[512];
	const Stats &s = r.stats;
	std::snprintf(b, sizeof b,
			"{\"suite\":\"%s\",\"case\":\"%s\",\"samples\":%d,\"mean_ms\":%.6f,\"p50_ms\":%.6f,\"p95_ms\":%.6f,"
			"\"min_ms\":%.6f,\"max_ms\":%.6f,\"items\":%lld}",
			json_escape(r.suite).c_str(), json_escape(r.name).c_str(), s.samples, s.mean, s.p50, s.p95, s.min, s.max, r.items);
	return b;
}

inline std::vector<Result> run(const Suite &suite, const std::string &filter = "", double scale = 1.0,
		const std::function<void(const Result &)> &on_result = nullptr) {
	std::vector<Result> out;
	for (const Case &c : suite.cases) {
		if (!filter.empty() && c.name.find(filter) == std::string::npos) continue;
		Run r(scale);
		c.body(r);
		out.push_back({suite.name, c.name, summarize(r.samples()), r.item_count()});
		if (on_result) on_result(out.back());
	}
	return out;
}

inline int run_cli(int argc, char **argv, const Suite &suite) {
	bool json = false;
	double scale = 1.0;
	std::string filter;
	for (int i = 1; i < argc; i++) {
		const std::string a = argv[i];
		if (a == "--json") json = true;
		else if (a == "--quick") scale = 0.2;
		else if (a == "--filter" && i + 1 < argc) filter = argv[++i];
		else {
			std::fprintf(stderr, "usage: %s [--json] [--quick] [--filter TEXT]\n", argv[0]);
			return 2;
		}
	}
	if (!json) std::printf("%-32s %8s %10s %10s %10s %12s\n", suite.name.c_str(), "samples", "p50 ms", "mean ms", "p95 ms", "ns/item");
	auto print = [&](const Result &r) {
		if (json) {
			std::printf("%s\n", to_json(r).c_str());
		} else {
			char per[32] = "";
			if (r.items > 0) std::snprintf(per, sizeof per, "%.1f", r.stats.p50 * 1e6 / double(r.items));
			std::printf("%-32s %8d %10.3f %10.3f %10.3f %12s\n", r.name.c_str(), r.stats.samples, r.stats.p50, r.stats.mean,
					r.stats.p95, per);
		}
		std::fflush(stdout);
	};
	const auto results = run(suite, filter, scale, print);
	if (results.empty()) {
		std::fprintf(stderr, "no case matches \"%s\"\n", filter.c_str());
		return 2;
	}
	return 0;
}

} // namespace current::perf
