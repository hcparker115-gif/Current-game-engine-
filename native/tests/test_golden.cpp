// Tests for the golden-test harness (src/core/golden.h).
#include "golden.h"

#include <cmath>
#include <cstdio>

using namespace current::golden;

static int failed = 0, checks = 0;
#define CHECK(cond, msg)                                              \
	do {                                                              \
		checks++;                                                     \
		if (!(cond)) {                                                \
			failed++;                                                 \
			std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, msg);  \
		}                                                             \
	} while (0)

static Trace sample(int n, uint64_t salt = 0, int change_at = -1) {
	Trace t;
	for (int i = 0; i < n; i++) {
		Hash h;
		h.i64(i).f64(i * 0.5).u64(i == change_at ? salt : 0);
		t.checkpoint(i * 10, "state", h.value(), "i=" + std::to_string(i));
	}
	return t;
}

int main() {
	// Hashing
	CHECK(Hash().f64(NAN).value() == Hash().f64(-NAN).value(), "every NaN hashes the same");
	CHECK(Hash().f64(0.0).value() != Hash().f64(-0.0).value(), "0.0 and -0.0 differ");
	CHECK(Hash().f32(0.1f).value() == Hash().f64(double(0.1f)).value(), "float hashes as its exact double");
	CHECK(Hash().str("ab").str("c").value() != Hash().str("a").str("bc").value(), "strings are length-prefixed");
	CHECK(Hash().i64(1).i64(2).value() != Hash().i64(2).i64(1).value(), "order matters");
	CHECK(hex(0xabcull) == "0000000000000abc", "hex is 16 digits");

	// Text round trip
	Trace a = sample(5);
	Trace b;
	std::string err;
	CHECK(Trace::parse(a.text(), b, &err) && b.entries.size() == 5, "text parses back");
	CHECK(compare(a, b).ok, "a parsed trace compares equal");
	CHECK(b.entries[2].note == "i=2" && b.entries[2].step == 20, "steps and notes survive");
	Trace c;
	CHECK(Trace::parse("# comment\n\n10 x 00000000000000ff note with spaces\r\n", c) && c.entries.size() == 1 &&
			c.entries[0].hash == 0xff && c.entries[0].note == "note with spaces",
		"comments, blank lines, CRLF and spaces in notes");
	CHECK(!Trace::parse("10 x 123\n", c, &err) && err.find("line 1") != std::string::npos, "a bad line is reported");
	Trace sp;
	sp.checkpoint(1, "two words", 1, "multi\nline");
	CHECK(sp.entries[0].label == "two_words" && sp.entries[0].note == "multi line", "labels and notes stay on one line");

	// Comparison
	Diff d = compare(sample(5), sample(5, 99, 3));
	CHECK(!d.ok && d.matched == 3, "first divergence found");
	CHECK(d.message.find("checkpoint 4 of 5") != std::string::npos && d.message.find("last match: 20 state") != std::string::npos,
		"report names the divergence and the last match");
	d = compare(sample(5), sample(3));
	CHECK(!d.ok && d.matched == 3 && d.message.find("ended early") != std::string::npos, "a short run is reported");
	d = compare(sample(3), sample(5));
	CHECK(!d.ok && d.message.find("2 more checkpoints") != std::string::npos, "a long run is reported");
	d = compare(Trace(), Trace());
	CHECK(d.ok, "two empty traces match");
	Trace notes = sample(5);
	notes.entries[1].note = "different note";
	CHECK(compare(sample(5), notes).ok, "notes are not compared");

	std::printf("%d checks, %d failed\n", checks, failed);
	return failed ? 1 : 0;
}
