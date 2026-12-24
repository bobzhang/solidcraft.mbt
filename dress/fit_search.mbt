// Ported from solidcore-blend's blend/fit_search.rs (`largest_that_fits`, with `FIT_CANDIDATES` of
// its candidates): the largest size of a blend that builds, found by building candidates.

///|
/// The largest whole multiple of `fit_step(size)` below `size` that `blend` builds. `blend` answers
/// a size that fails with the size its refusal names as the largest that fits, if it names one; what
/// this package can't judge it raises, which ends the search.
fn[T] largest_that_fits(
  size : Double,
  hint : Double?,
  blend : (Double) -> Result[T, Double?] raise DressError,
) -> (Double, T)? raise DressError {
  let budget : Int32 = 22
  let q = fit_step(size)
  let mut hi = (size / q).ceil().to_int64()
  let mut lo = 0L
  let mut best : T? = None
  let attempted : Array[Int64] = []
  // an estimate near the size refused says nothing of where the largest lies
  let lead = (estimate : Double, refused : Double) => {
    if estimate < 0.99 * refused {
      Some((estimate / q * (1.0 + 1.0e-12)).floor().to_int64())
    } else {
      None
    }
  }
  let mut next_hint = match hint {
    Some(e) => lead(e, size)
    None => None
  }
  let mut climb : Int64? = None
  let mut led : Int32 = 0
  let mut tried : Int32 = 0
  let mut failed_hint = false
  while hi - lo > 1L && tried < budget {
    let cap = 1L << (budget - 1 - tried)
    let mut guided : (Int64, Bool)? = None
    if led < 6 && hi - lo <= cap && (best is Some(_) || !failed_hint) {
      let h = next_hint
      next_hint = None
      guided = match h {
        Some(h) if lo < h && h < hi && !attempted.contains(h) => Some((h, true))
        _ =>
          match climb {
            Some(step) => {
              let up = lo + step
              Some((if up < hi - 1L { up } else { hi - 1L }, false))
            }
            None => None
          }
      }
    }
    let (n, from_hint) = match guided {
      Some(g) => {
        led += 1
        g
      }
      None =>
        if best is Some(_) || tried == 0 {
          (lo + (hi - lo) / 2L, false)
        } else {
          let root = whole_root(hi * hi / 2L)
          (if root < cap { root } else { cap }, false)
        }
    }
    if attempted.contains(n) {
      hi = n
      climb = None
      continue
    }
    attempted.push(n)
    tried += 1
    match blend(n.to_double() * q) {
      Ok(b) => {
        let step = n - lo
        lo = n
        best = Some(b)
        for m in attempted {
          if m > n && m < hi {
            hi = m
          }
        }
        climb = if from_hint {
          Some(1L)
        } else if guided is Some(_) {
          Some(step * 2L)
        } else {
          None
        }
      }
      Err(named) => {
        if best is Some(_) || (!from_hint && tried > 1) {
          hi = n
        } else if from_hint {
          failed_hint = true
        }
        climb = None
        next_hint = match named {
          Some(s) => lead(s, n.to_double() * q)
          None => None
        }
      }
    }
  }
  match best {
    Some(b) => Some((lo.to_double() * q, b))
    None => None
  }
}

///|
/// The whole part of a square root.
fn whole_root(x : Int64) -> Int64 {
  let mut r = x.to_double().sqrt().floor().to_int64()
  while r * r > x {
    r -= 1L
  }
  while (r + 1L) * (r + 1L) <= x {
    r += 1L
  }
  r
}
