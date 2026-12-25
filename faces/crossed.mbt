// New in this port, not ported: how far the edges of a finished body run over one another. The
// original has its kernel's check at the end of every step (`Brep::check`); a body it lets
// through has no such edges.

///|
/// How far edges of one face run over one another, in millimetres: the widest strip between two
/// edges where they lie the wrong way round. `None` where no face has edges that cross by more
/// than `least`, or where the body's faces can't be read.
pub fn crossed_edges(body : @brep.Brep, least~ : Double = 1.0e-3) -> Double? {
  let mut most = 0.0
  for f in body.faces {
    let wide = widest_overlap(f) catch { _ => continue }
    most = fmax(most, wide)
  }
  if most > least {
    Some(most)
  } else {
    None
  }
}

///|
fn widest_overlap(f : @brep.Face) -> Double raise FacesError {
  let edges = edges_in(f)
  let size = (f.domain.0.1 - f.domain.0.0, f.domain.1.1 - f.domain.1.0)
  let mut most = 0.0
  for i, a in edges {
    for b in edges[:i] {
      let near = b.beside(a)
      if near.is_empty() {
        continue
      }
      let places : Array[(Double, Double)] = []
      for p in a.beside(b) {
        for q in near {
          if p.meets(q) &&
            crossing_at(a.curve, b.curve, p, q, size) is Some(at) &&
            !places
            .iter()
            .any(o => (o.0 - at.0).abs() + (o.1 - at.1).abs() < 1.0e-9) {
            places.push(at)
          }
        }
      }
      if places.is_empty() {
        continue
      }
      let one = overlap(f, a.curve, b.curve, places)
      let two = overlap(f, b.curve, a.curve, places.map(p => (p.1, p.0)))
      most = fmax(most, fmin(one, two))
    }
  }
  most
}

///|
/// How far `c` runs over `d`, which it crosses at `places` (on `c` and on `d`). The crossings
/// divide `c` into pieces that lie by turns on either side of `d`; the side where it doesn't get
/// far is the wrong one.
fn overlap(
  f : @brep.Face,
  c : @brep.Curve2,
  d : @brep.Curve2,
  places : Array[(Double, Double)],
) -> Double raise FacesError {
  let form = f.parameters()
  let on = (c : @brep.Curve2, t : Double) => {
    let p = pcurve_at(c, t).0
    surface_at(form, p.x, p.y).0
  }
  let (t0, t1) = ends_of(d)
  let there : Array[(Double, @values.Vec3)] = []
  for i in 0..<=32 {
    let t = t0 + (t1 - t0) * i.to_double() / 32.0
    there.push((t, on(d, t)))
  }
  let off = (p : @values.Vec3) => {
    let mut k : Int32 = 0
    for i, q in there {
      if (q.1 - p).len() < (at(there, k).1 - p).len() {
        k = i
      }
    }
    let mut lo = at(there, if k > 0 { k - 1 } else { 0 }).0
    let mut hi = at(there, if k < 32 { k + 1 } else { 32 }).0
    for _ in 0..<40 {
      let third = (hi - lo) / 3.0
      if (on(d, lo + third) - p).len() < (on(d, hi - third) - p).len() {
        hi = hi - third
      } else {
        lo = lo + third
      }
    }
    (on(d, 0.5 * (lo + hi)) - p).len()
  }
  let (s0, s1) = ends_of(c)
  let cuts = [s0, ..places.map(p => p.0), s1]
  cuts.sort()
  let far = [0.0, 0.0]
  for k in 0..<(cuts.length() - 1) {
    let (from, to) = (at(cuts, k), at(cuts, k + 1))
    for i in 0..<=8 {
      let p = on(c, from + (to - from) * i.to_double() / 8.0)
      far[k % 2] = fmax(far[k % 2], off(p))
    }
  }
  fmin(far[0], far[1])
}
