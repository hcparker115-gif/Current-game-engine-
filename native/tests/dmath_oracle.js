// Oracle for tests/test_dmath.cpp: V8's Math functions (fdlibm) over the same
// generated inputs. Prints one hash per function; the C++ kit must match.
//   node tests/dmath_oracle.js > tests/dmath_expected.txt
"use strict";
const N = 200000;
let s = 0x2545f4914f6cdd1dn;
const M = (1n << 64n) - 1n;
function next() {  // splitmix64, as in test_dmath.cpp
  s = (s + 0x9e3779b97f4a7c15n) & M;
  let z = s;
  z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & M;
  z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & M;
  return z ^ (z >> 31n);
}
const unit = () => Number(next() >> 11n) * 2 ** -53;
const buf = new DataView(new ArrayBuffer(8));
function fromBits(b) { buf.setBigUint64(0, b, true); return buf.getFloat64(0, true); }
function input(kind) {  // the same mix of ranges as test_dmath.cpp
  const u = unit();
  switch (kind % 6) {
    case 0: return -4 + 8 * u;
    case 1: return -1000 + 2000 * u;
    case 2: return -800000 + 1600000 * u;
    case 3: return (u - 0.5) * 2 ** -20;
    case 4: { let b = next(); b &= ~(0x7ffn << 52n); b |= BigInt(900 + Number(next() % 143n)) << 52n; return fromBits(b); }
    default: return -750 + 1460 * u;
  }
}
const SPECIAL = [0, -0, 1, -1, 0.5, Math.PI, -Math.PI, Math.PI / 2, Math.PI / 4, 1e-300, 5e-324, -5e-324, 709.78, -745.1,
  710, 1e300, Infinity, -Infinity, NaN, 2 ** 19 * Math.PI / 2 - 1, 3.0, 0.75, 1.25, 2.4375];
function fnv() {
  let h = 0xcbf29ce484222325n;
  return {
    put(v) {
      let b;
      if (Number.isNaN(v)) b = 0x7ff8000000000000n;  // NaN payloads are not portable
      else { buf.setFloat64(0, v, true); b = buf.getBigUint64(0, true); }
      for (let i = 0n; i < 64n; i += 8n) { h ^= (b >> i) & 0xffn; h = (h * 0x100000001b3n) & M; }
    },
    hex() { return h.toString(16).padStart(16, "0"); },
  };
}
// sin and cos are compared below 800,000 only: beyond fdlibm's fast reduction the
// kit wraps the angle with fmod instead (deterministic, but not V8's result).
const small = (f) => (x) => (Math.abs(x) < 800000 ? f(x) : 0);
const fns = {
  sin: small(Math.sin), cos: small(Math.cos), atan: (x) => Math.atan(x),
  exp: (x) => Math.exp(x), log: (x) => Math.log(Math.abs(x)),
};
const xs = [...SPECIAL];
for (let i = 0; i < N; i++) xs.push(input(i));
const ys = [...SPECIAL].reverse();
for (let i = 0; i < N; i++) ys.push(input(i + 3));
for (const [name, f] of Object.entries(fns)) {
  const h = fnv();
  for (const x of xs) h.put(f(x));
  console.log(`${name} ${h.hex()}`);
}
for (const [name, f] of [["atan2", Math.atan2], ["hypot", Math.hypot]]) {
  const h = fnv();
  for (let i = 0; i < xs.length; i++) h.put(f(ys[i], xs[i]));
  console.log(`${name} ${h.hex()}`);
}
// Mulberry32, as JS games write it.
function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
{
  const h = fnv();
  for (const seed of [1, 42, 123456789, 4294967295]) { const r = mulberry32(seed); for (let i = 0; i < 10000; i++) h.put(r()); }
  console.log(`mulberry32 ${h.hex()}`);
}
