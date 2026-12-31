// The SHA-256 of FIPS 180-4, by which a design's package says which design its caches are of. New
// in this port: the original has it from a library.

///|
let sha256_rounds : ReadOnlyArray[UInt32] = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
  0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
  0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
  0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
  0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
  0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
  0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
  0xc67178f2,
]

///|
/// The SHA-256 of the bytes, as 64 hexadecimal digits.
pub fn sha256(bytes : BytesView) -> String {
  let n = bytes.length()
  let state : FixedArray[UInt32] = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
    0x5be0cd19,
  ]
  let words : FixedArray[UInt32] = FixedArray::make(64, 0)
  // the bytes, a 1 bit, zeros, and their number of bits in the last eight
  let blocks = (n + 8) / 64 + 1
  let bits = n.to_int64().reinterpret_as_uint64() * 8UL
  let byte = (i : Int32) => {
    if i < n {
      bytes[i].to_uint()
    } else if i == n {
      0x80U
    } else {
      let left = blocks * 64 - 1 - i
      if left < 8 {
        ((bits >> (left * 8)) & 0xffUL).to_uint()
      } else {
        0U
      }
    }
  }
  let turn = (x : UInt32, k : Int32) => (x >> k) | (x << (32 - k))
  for block in 0..<blocks {
    for i in 0..<16 {
      let k = block * 64 + i * 4
      words[i] = (byte(k) << 24) |
        (byte(k + 1) << 16) |
        (byte(k + 2) << 8) |
        byte(k + 3)
    }
    for i in 16..<64 {
      let a = words[i - 15]
      let b = words[i - 2]
      words[i] = words[i - 16] +
        (turn(a, 7) ^ turn(a, 18) ^ (a >> 3)) +
        words[i - 7] +
        (turn(b, 17) ^ turn(b, 19) ^ (b >> 10))
    }
    let s = state.copy()
    for i in 0..<64 {
      let e = s[4]
      let a = s[0]
      let t = s[7] +
        (turn(e, 6) ^ turn(e, 11) ^ turn(e, 25)) +
        ((e & s[5]) ^ (e.lnot() & s[6])) +
        sha256_rounds[i] +
        words[i]
      let u = (turn(a, 2) ^ turn(a, 13) ^ turn(a, 22)) +
        ((a & s[1]) ^ (a & s[2]) ^ (s[1] & s[2]))
      s[7] = s[6]
      s[6] = s[5]
      s[5] = e
      s[4] = s[3] + t
      s[3] = s[2]
      s[2] = s[1]
      s[1] = a
      s[0] = t + u
    }
    for i in 0..<8 {
      state[i] += s[i]
    }
  }
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for word in state {
    for k in 0..<8 {
      let d = ((word >> (28 - 4 * k)) & 0xfU).reinterpret_as_int()
      out.write_char(digits[d].to_int().unsafe_to_char())
    }
  }
  out.to_string()
}
