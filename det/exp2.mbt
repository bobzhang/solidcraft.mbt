// origin: FreeBSD /usr/src/lib/msun/src/s_exp2.c, as musl and the Rust libm
// crate have it.
//
// Copyright (c) 2005 David Schultz <das@FreeBSD.ORG>
// All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
// 1. Redistributions of source code must retain the above copyright
//    notice, this list of conditions and the following disclaimer.
// 2. Redistributions in binary form must reproduce the above copyright
//    notice, this list of conditions and the following disclaimer in the
//    documentation and/or other materials provided with the distribution.
//
// THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
// ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
// ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
// FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
// DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
// OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
// HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
// LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
// OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
// SUCH DAMAGE.

///|
/// `2^x`: `x = k + i/256 + z`, `|z| <= 2^-9`, so `2^x` is `2^k` times
/// `2^(i/256 + eps[i])`, from the table, times a polynomial for
/// `2^(z - eps[i])` (Gal's accurate tables).
pub fn exp2(x : Double) -> Double {
  let ix = high_word(x) & 0x7fffffffU
  if ix >= 0x408ff000U {
    // |x| >= 1022 or NaN
    if x.is_nan() {
      return x
    }
    if x >= 1024.0 {
      return @double.infinity
    }
    if x <= -1075.0 {
      return 0.0
    }
  } else if ix < 0x3c900000U {
    return 1.0 + x // |x| < 2^-54
  }
  let redux = 0x1.8p44 // 1.5 2^52 / 256: the sum's last bits are x's nearest i/256
  let u = x + redux
  let i0 = low_word(u) + 128U
  let k = i0.reinterpret_as_int() >> 8
  let i = (i0 & 255U).reinterpret_as_int() * 2
  let t = exp2_table[i]
  let z = x - (u - redux) - exp2_table[i + 1]
  let r = t +
    t *
    z *
    (
      0x1.62e42fefa39efp-1 +
      z *
      (
        0x1.ebfbdff82c575p-3 +
        z *
        (
          0x1.c6b08d704a0a6p-5 +
          z * (0x1.3b2ab88f70400p-7 + z * 0x1.5d88003875c74p-10)
        )
      )
    )
  scalbn(r, k)
}

///|
/// For `i` in `0..<256`, with `v = (i - 128) / 256`: `2^(v + eps)`, then `eps`.
///
/// `eps` is the smallest number that makes `v + eps` a double and brings
/// `2^(v + eps)` within `2^-12` ulp of one: the rule is how this table was
/// computed again, not copied from the original.
let exp2_table : FixedArray[Double] = [
  0x1.6a09e667f3d5dp-1, 0x1.988p-44, 0x1.6b052fa751744p-1, 0x1.8p-50, 0x1.6c012750bd9fep-1,
  -0x1.878p-45, 0x1.6cfdcddd476bfp-1, 0x1.ecp-46, 0x1.6dfb23c651a29p-1, -0x1.8p-50,
  0x1.6ef9298593ae3p-1, -0x1.cp-52, 0x1.6ff7df9519386p-1, -0x1.fd8p-45, 0x1.70f7466f42da3p-1,
  -0x1.c88p-45, 0x1.71f75e8ec5fc3p-1, 0x1.3cp-46, 0x1.72f8286eacf05p-1, -0x1.83p-44,
  0x1.73f9a48a58152p-1, -0x1.0cp-47, 0x1.74fbd35d7ccfcp-1, 0x1.f88p-45, 0x1.75feb564267f1p-1,
  0x1.3ep-47, 0x1.77024b1ab6d48p-1, -0x1.7dp-45, 0x1.780694fde5d38p-1, -0x1.dp-50,
  0x1.790b938ac1dp-1, 0x1.3p-49, 0x1.7a11473eb0178p-1, -0x1.dp-49, 0x1.7b17b0976d06p-1,
  0x1.04p-45, 0x1.7c1ed0130c133p-1, 0x1.0p-53, 0x1.7d26a62ff8636p-1, -0x1.69p-45,
  0x1.7e2f336cf4e3bp-1, -0x1.2ep-47, 0x1.7f3878491c3e8p-1, -0x1.458p-45, 0x1.80427543e1b4ep-1,
  0x1.3p-44, 0x1.814d2add1071ap-1, 0x1.fp-47, 0x1.82589994ccd7ep-1, -0x1.1cp-45,
  0x1.8364c1eb942dp-1, 0x1.9dp-45, 0x1.8471a4623cab5p-1, 0x1.71p-43, 0x1.857f4179f5bbcp-1,
  0x1.26p-45, 0x1.868d99b4491afp-1, -0x1.2c4p-44, 0x1.879cad931a395p-1, -0x1.3p-45,
  0x1.88ac7d98a65b8p-1, -0x1.a8p-45, 0x1.89bd0a47858p-1, -0x1.dp-49, 0x1.8ace5422aa223p-1,
  0x1.328p-44, 0x1.8be05bad619fap-1, 0x1.2b4p-43, 0x1.8cf3216b54383p-1, -0x1.edp-45,
  0x1.8e06a5e08664cp-1, -0x1.05p-45, 0x1.8f1ae99157807p-1, 0x1.828p-45, 0x1.902fed0282c0ep-1,
  -0x1.cbp-46, 0x1.9145b0b91ff96p-1, -0x1.5ep-47, 0x1.925c353aa2ff9p-1, 0x1.54p-48,
  0x1.93737b0cdc64ap-1, 0x1.72p-46, 0x1.948b82b5f98aep-1, -0x1.9p-47, 0x1.95a44cbc852cbp-1,
  0x1.568p-45, 0x1.96bdd9a766f21p-1, -0x1.6dp-44, 0x1.97d829fde4e2ap-1, -0x1.1p-47,
  0x1.98f33e47a23a3p-1, 0x1.dp-45, 0x1.9a0f170ca0604p-1, -0x1.8a4p-44, 0x1.9b2bb4d53ff89p-1,
  0x1.55cp-44, 0x1.9c49182a3f15bp-1, 0x1.6b8p-45, 0x1.9d674194bb8c5p-1, -0x1.cp-49,
  0x1.9e86319e3238ep-1, 0x1.7dp-46, 0x1.9fa5e8d07f302p-1, 0x1.64p-46, 0x1.a0c667b5de54dp-1,
  -0x1.5p-48, 0x1.a1e7aed8eb8f6p-1, 0x1.9ep-47, 0x1.a309bec4a2e27p-1, 0x1.ad8p-45,
  0x1.a42c980460a5dp-1, -0x1.afp-46, 0x1.a5503b23e259bp-1, 0x1.b6p-47, 0x1.a674a8af46213p-1,
  0x1.888p-44, 0x1.a799e1330b3a7p-1, 0x1.12p-46, 0x1.a8bfe53c12e8dp-1, 0x1.6cp-47,
  0x1.a9e6b5579fcd2p-1, -0x1.9b8p-45, 0x1.ab0e521356fb8p-1, 0x1.b7p-45, 0x1.ac36bbfd3f381p-1,
  0x1.9p-50, 0x1.ad5ff3a3c264p-1, -0x1.094p-44, 0x1.ae89f995ad442p-1, 0x1.fep-46,
  0x1.afb4ce622f367p-1, 0x1.65p-46, 0x1.b0e07298db79p-1, 0x1.fd4p-45, 0x1.b20ce6c9a89a9p-1,
  0x1.27p-46, 0x1.b33a2b84f1a4bp-1, 0x1.d47p-43, 0x1.b468415b747e7p-1, -0x1.838p-44,
  0x1.b59728de5593ap-1, 0x1.8p-54, 0x1.b6c6e29f1c56ap-1, 0x1.adp-47, 0x1.b7f76f2fb5e5p-1,
  0x1.e8p-50, 0x1.b928cf22749b2p-1, -0x1.4cp-47, 0x1.ba5b030a10603p-1, -0x1.d7p-47,
  0x1.bb8e0b79a6f66p-1, 0x1.d9p-47, 0x1.bcc1e904bc1ffp-1, 0x1.2ap-47, 0x1.bdf69c3f3a16fp-1,
  -0x1.f78p-46, 0x1.bf2c25bd71db8p-1, -0x1.0ap-46, 0x1.c06286141b2e9p-1, -0x1.14p-46,
  0x1.c199bdd8552ep-1, 0x1.bep-47, 0x1.c2d1cd9fa64eep-1, -0x1.94p-47, 0x1.c40ab5fffd02fp-1,
  -0x1.edp-47, 0x1.c544778fafd15p-1, 0x1.966p-44, 0x1.c67f12e57d0cbp-1, -0x1.a1p-46,
  0x1.c7ba88988c1b6p-1, -0x1.8458p-42, 0x1.c8f6d9406e733p-1, -0x1.a48p-46, 0x1.ca3405751c4dfp-1,
  0x1.bp-51, 0x1.cb720dcef9094p-1, 0x1.14p-47, 0x1.ccb0f2e6d1689p-1, 0x1.02p-48,
  0x1.cdf0b555dc412p-1, 0x1.36p-48, 0x1.cf3155b5bab3bp-1, -0x1.69p-47, 0x1.d072d4a0789bcp-1,
  0x1.9ap-47, 0x1.d1b532b08c8fap-1, -0x1.5ep-46, 0x1.d2f87080d8a85p-1, 0x1.d28p-46,
  0x1.d43c8eacaa203p-1, 0x1.1ap-47, 0x1.d5818dcfba491p-1, 0x1.fp-50, 0x1.d6c76e862e6a1p-1,
  -0x1.3ap-47, 0x1.d80e316c9834ep-1, -0x1.cd8p-47, 0x1.d955d71ff609p-1, 0x1.4cp-48,
  0x1.da9e603db32aep-1, 0x1.f9p-48, 0x1.dbe7cd63a8325p-1, 0x1.98p-49, 0x1.dd321f301b445p-1,
  -0x1.52p-48, 0x1.de7d5641c05bfp-1, -0x1.d7p-46, 0x1.dfc97337b9aecp-1, -0x1.614p-46,
  0x1.e11676b197d5ep-1, 0x1.b48p-47, 0x1.e264614f5a3e7p-1, 0x1.0cep-43, 0x1.e3b333b16ee5cp-1,
  0x1.c68p-47, 0x1.e502ee78b3fb4p-1, -0x1.93p-47, 0x1.e653924676d68p-1, -0x1.5p-49,
  0x1.e7a51fbc74c44p-1, -0x1.7f8p-47, 0x1.e8f7977cdb726p-1, -0x1.37p-48, 0x1.ea4afa2a490e8p-1,
  0x1.5dp-49, 0x1.eb9f4867ccae4p-1, 0x1.61ap-46, 0x1.ecf482d8e680dp-1, 0x1.55p-48,
  0x1.ee4aaa2188514p-1, 0x1.64p-51, 0x1.efa1bee615a13p-1, -0x1.e8p-49, 0x1.f0f9c1cb64106p-1,
  -0x1.a88p-48, 0x1.f252b376bb963p-1, -0x1.c9p-45, 0x1.f3ac948dd7275p-1, 0x1.ap-53,
  0x1.f50765b6e4524p-1, -0x1.4fp-48, 0x1.f6632798844fdp-1, 0x1.a8p-51, 0x1.f7bfdad9cbe38p-1,
  0x1.abcp-48, 0x1.f91d802243c82p-1, -0x1.46p-50, 0x1.fa7c1819e9119p-1, 0x1.7a2p-47,
  0x1.fbdba3692d511p-1, -0x1.0ep-51, 0x1.fd3c22b8f7194p-1, -0x1.0de8p-46, 0x1.fe9d96b2a23eep-1,
  0x1.e43p-49, 0x1.0p0, 0.0, 0x1.00b1afa5abcbep0, -0x1.34p-52, 0x1.0163da9fb3303p0,
  -0x1.217p-46, 0x1.02168143b0282p0, 0x1.a4p-52, 0x1.02c9a3e77806cp0, 0x1.f98p-49,
  0x1.037d42e11bbcap0, -0x1.74p-51, 0x1.04315e86e7f89p0, 0x1.83p-50, 0x1.04e5f72f65467p0,
  -0x1.a3fp-46, 0x1.059b0d315855ap0, -0x1.284p-47, 0x1.0650a0e3c1f95p0, 0x1.16p-48,
  0x1.0706b29ddf71ap0, 0x1.524p-46, 0x1.07bd42b72a82dp0, -0x1.9ap-49, 0x1.0874518759bdp0,
  0x1.64p-49, 0x1.092bdf66607c8p0, -0x1.078p-47, 0x1.09e3ecac6f383p0, -0x1.8p-54,
  0x1.0a9c79b1f393p0, 0x1.fap-48, 0x1.0b5586cf988fcp0, -0x1.ac8p-48, 0x1.0c0f145e46c8ap0,
  0x1.9cp-50, 0x1.0cc922b724816p0, 0x1.52p-47, 0x1.0d83b23395dd8p0, -0x1.adp-48,
  0x1.0e3ec32d3d1f3p0, 0x1.bacp-46, 0x1.0efa55fdfa9a6p0, -0x1.4e8p-47, 0x1.0fb66affed2fp0,
  -0x1.d3p-47, 0x1.1073028d7234bp0, 0x1.15p-48, 0x1.11301d0125b5bp0, 0x1.cp-49, 0x1.11edbab5e2af9p0,
  0x1.6bcp-46, 0x1.12abdc06c31d5p0, 0x1.84p-49, 0x1.136a814f2047dp0, -0x1.edp-47,
  0x1.1429aaea92de9p0, 0x1.8ep-49, 0x1.14e95934f3138p0, 0x1.b4p-49, 0x1.15a98c8a58e71p0,
  0x1.53p-47, 0x1.166a45471c3dfp0, 0x1.338p-47, 0x1.172b83c7d511p0, -0x1.1acp-45,
  0x1.17ed48695bb9fp0, -0x1.5dp-47, 0x1.18af9388c8d93p0, -0x1.c88p-46, 0x1.1972658375d66p0,
  0x1.1fp-46, 0x1.1a35beb6fcba7p0, 0x1.048p-46, 0x1.1af99f81387e3p0, -0x1.739p-43,
  0x1.1bbe084045d54p0, 0x1.4e4p-45, 0x1.1c82f95281c43p0, -0x1.a2p-47, 0x1.1d4873168b9b2p0,
  0x1.38p-49, 0x1.1e0e75eb44031p0, 0x1.acp-49, 0x1.1ed5022fcd938p0, 0x1.19p-47, 0x1.1f9c18438cdf7p0,
  -0x1.b78p-46, 0x1.2063b88628d8fp0, 0x1.d94p-45, 0x1.212be3578a81ep0, 0x1.8p-50,
  0x1.21f49917ddd41p0, 0x1.b34p-45, 0x1.22bdda2791323p0, 0x1.9f8p-46, 0x1.2387a6e7561e7p0,
  -0x1.9c8p-46, 0x1.2451ffb821427p0, 0x1.23p-47, 0x1.251ce4fb2a602p0, -0x1.348p-46,
  0x1.25e85711ecebp0, 0x1.27p-46, 0x1.26b4565e27d16p0, 0x1.1dp-46, 0x1.2780e341de00fp0,
  0x1.1eep-44, 0x1.284dfe1f5633ep0, -0x1.4cp-46, 0x1.291ba7591bb3p0, -0x1.3d8p-46,
  0x1.29e9df51fdf09p0, 0x1.8bp-47, 0x1.2ab8a66d10e9bp0, -0x1.27cp-45, 0x1.2b87fd0dada3ap0,
  0x1.a34p-45, 0x1.2c57e39771af9p0, -0x1.08p-46, 0x1.2d285a6e402d9p0, -0x1.edp-47,
  0x1.2df961f641579p0, -0x1.42p-48, 0x1.2ecafa93e2ecfp0, -0x1.498p-45, 0x1.2f9d24abd8822p0,
  -0x1.63p-46, 0x1.306fe0a31b625p0, -0x1.236p-44, 0x1.31432edeea50bp0, -0x1.0df8p-40,
  0x1.32170fc4cd7b8p0, -0x1.248p-45, 0x1.32eb83ba8e9a2p0, -0x1.598p-45, 0x1.33c08b2641766p0,
  0x1.edp-46, 0x1.3496266e3fa27p0, -0x1.cp-50, 0x1.356c55f929f0fp0, -0x1.0d8p-44,
  0x1.36431a2de88b9p0, 0x1.2c8p-45, 0x1.371a7373aaa39p0, 0x1.06p-45, 0x1.37f26231e74fep0,
  -0x1.66p-46, 0x1.38cae6d05d838p0, -0x1.aep-47, 0x1.39a401b713ec3p0, -0x1.472p-43,
  0x1.3a7db34e5a02p0, 0x1.82p-47, 0x1.3b57fbfec6e95p0, 0x1.e8p-44, 0x1.3c32dc313a8f2p0,
  0x1.f8p-49, 0x1.3d0e544ede122p0, -0x1.7ap-46, 0x1.3dea64c1234bbp0, 0x1.63p-45,
  0x1.3ec70df1c4eccp0, -0x1.8a6p-43, 0x1.3fa4504ac7e8cp0, -0x1.cdcp-44, 0x1.40822c367a0bbp0,
  0x1.5b8p-45, 0x1.4160a21f72e95p0, 0x1.ecp-46, 0x1.423fb27094646p0, -0x1.36p-46,
  0x1.431f5d950a92p0, 0x1.398p-45, 0x1.43ffa3f84b9ebp0, 0x1.ap-48, 0x1.44e0860618919p0,
  -0x1.6cp-48, 0x1.45c2042a7d201p0, -0x1.bcp-47, 0x1.46a41ed1d0016p0, -0x1.28p-46,
  0x1.4786d668b3326p0, 0x1.0ep-44, 0x1.486a2b5c13cp0, -0x1.d4p-45, 0x1.494e1e192af04p0,
  0x1.c2p-47, 0x1.4a32af0d7d372p0, -0x1.e5p-46, 0x1.4b17dea6db801p0, 0x1.78p-47,
  0x1.4bfdad53629e1p0, -0x1.38p-46, 0x1.4ce41b817c132p0, 0x1.08p-47, 0x1.4dcb299fddddbp0,
  0x1.c7p-45, 0x1.4eb2d81d8ab96p0, -0x1.cep-46, 0x1.4f9b2769d2d02p0, 0x1.92p-46,
  0x1.508417f4531c1p0, -0x1.8cp-47, 0x1.516daa2cf662ap0, -0x1.ap-48, 0x1.5257de83f51eap0,
  0x1.a08p-43, 0x1.5342b569d4edap0, -0x1.6d8p-45, 0x1.542e2f4f6ac1ap0, -0x1.244p-44,
  0x1.551a4ca5d94dbp0, 0x1.83cp-43, 0x1.56070dde9116bp0, 0x1.4bp-45, 0x1.56f4736b529dep0,
  0x1.15ap-43, 0x1.57e27dbe2c40ep0, -0x1.9ep-45, 0x1.58d12d497c76fp0, -0x1.308p-45,
  0x1.59c0827ff0b4cp0, 0x1.decp-43, 0x1.5ab07dd485427p0, -0x1.4p-51, 0x1.5ba11fba87af4p0,
  0x1.008p-44, 0x1.5c9268a59460bp0, -0x1.6c8p-45, 0x1.5d84590998e3fp0, 0x1.69ap-43,
  0x1.5e76f15ad20e1p0, -0x1.b4p-46, 0x1.5f6a320dcebcap0, 0x1.77p-46, 0x1.605e1b976dcb8p0,
  0x1.6f8p-45, 0x1.6152ae6cdf715p0, 0x1.1p-47, 0x1.6247eb03a5531p0, -0x1.5dp-46,
  0x1.633dd1d1929b5p0, -0x1.2dp-46, 0x1.6434634ccc313p0, -0x1.a8p-49, 0x1.652b9febc8efap0,
  -0x1.86p-45, 0x1.6623882553397p0, 0x1.1fep-40, 0x1.671c1c708328ep0, -0x1.72p-44,
  0x1.68155d44ca97ep0, 0x1.68p-49, 0x1.690f4b19e9471p0, -0x1.978p-45,
]
