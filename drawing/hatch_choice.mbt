// Ported from crates/viewport/src/hatch.rs: which hatch each cut body gets, so that bodies that
// touch differ.

///|
/// How many spacings a hatch may have; each at 45 and at 135 degrees.
const HATCH_COLOURS : Int32 = 3

///|
/// Cut faces nearer than this, as a share of the whole cut's size, touch.
const HATCH_TOUCH : Double = 1.0e-3

///|
/// The number a body's name gives (FNV-1a).
fn hatch_seed(name : String) -> UInt64 {
  let mut h = 0xcbf29ce484222325UL
  for b in @utf8.encode(name) {
    h = (h ^ b.to_uint64()) * 0x100000001b3UL
  }
  h
}

///|
fn mixed(z : UInt64) -> UInt64 {
  let z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9UL
  let z = (z ^ (z >> 27)) * 0x94d049bb133111ebUL
  z ^ (z >> 31)
}

///|
/// The hatch of each body, by its seed and its outline on paper: twice the spacing's number, and
/// one more for 135 degrees.
fn choose_hatches(
  seeds : Array[UInt64],
  outlines : Array[Array[(Vec2, Vec2)]],
) -> Array[Int32] {
  let n = seeds.length()
  let near = touching(outlines)
  let order = Array::makei(n, i => i)
  order.sort_by((a, b) => {
    match seeds[a].compare(seeds[b]) {
      0 => a - b
      c => c
    }
  })
  let out = Array::make(n, -1)
  for i in order {
    let taken = near[i].map(j => out[j]).filter(h => h >= 0)
    let own = (mixed(seeds[i]) % 6UL).to_int()
    let mut best = -1
    let mut fewest = n + 1
    for k in 0..<HATCH_COLOURS {
      for other in [false, true] {
        let h = (own / 2 + k) % HATCH_COLOURS * 2 +
          (if other { 1 - own % 2 } else { own % 2 })
        let count = taken.iter().filter(t => t == h).count()
        if count < fewest {
          best = h
          fewest = count
        }
      }
    }
    out[i] = best
  }
  out
}

///|
fn segment_distance(x : (Vec2, Vec2), y : (Vec2, Vec2)) -> Double {
  let (a, b) = x
  let (c, d) = y
  let side = (p : Vec2, q : Vec2, r : Vec2) => cross(q - p, r - p)
  let (d1, d2) = (side(c, d, a), side(c, d, b))
  let (d3, d4) = (side(a, b, c), side(a, b, d))
  let apart = (u : Double, v : Double) => {
    (u > 0.0 && v < 0.0) || (u < 0.0 && v > 0.0)
  }
  if apart(d1, d2) && apart(d3, d4) {
    return 0.0
  }
  let to = (p : Vec2, s : Vec2, e : Vec2) => {
    let se = e - s
    let l2 = se.dot(se)
    let t = if l2 > 0.0 {
      fmax(0.0, fmin(1.0, (p - s).dot(se) / l2))
    } else {
      0.0
    }
    (p - (s + se.scale(t))).len()
  }
  fmin(fmin(to(a, c, d), to(b, c, d)), fmin(to(c, a, b), to(d, a, b)))
}

///|
/// Whether `p` lies inside the outline.
fn inside_outline(outline : Array[(Vec2, Vec2)], p : Vec2) -> Bool {
  outline
  .iter()
  .filter(s => {
    let (a, b) = s
    (a.y > p.y) != (b.y > p.y) &&
    a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) > p.x
  })
  .count() %
  2 ==
  1
}

///|
/// For each cut body, those its cut touches or overlaps.
fn touching(outlines : Array[Array[(Vec2, Vec2)]]) -> Array[Array[Int32]] {
  let out : Array[Array[Int32]] = Array::makei(outlines.length(), _ => [])
  let boxes = outlines.map(o => {
    Aabb2::from_iter(o.iter().flat_map(s => [s.0, s.1].iter()))
  })
  let mut all : Aabb2? = None
  for i, box in boxes {
    if !outlines[i].is_empty() {
      all = Some(
        match all {
          None => box
          Some(a) =>
            {
              min: vec2(fmin(a.min.x, box.min.x), fmin(a.min.y, box.min.y)),
              max: vec2(fmax(a.max.x, box.max.x), fmax(a.max.y, box.max.y)),
            }
        },
      )
    }
  }
  guard all is Some(all) else { return out }
  let extent = (all.max - all.min).len()
  guard finite(extent) && extent > 0.0 else { return out }
  let eps = extent * HATCH_TOUCH
  let clear = (a : Aabb2, b : Aabb2) => {
    a.min.x - b.max.x > eps ||
    b.min.x - a.max.x > eps ||
    a.min.y - b.max.y > eps ||
    b.min.y - a.max.y > eps
  }
  let of = (s : (Vec2, Vec2)) => Aabb2::from_iter([s.0, s.1].iter())
  for i in 0..<outlines.length() {
    for j in (i + 1)..<outlines.length() {
      if outlines[i].is_empty() ||
        outlines[j].is_empty() ||
        clear(boxes[i], boxes[j]) {
        continue
      }
      let near = outlines[i].filter(s => !clear(of(s), boxes[j]))
      let theirs = outlines[j].filter(s => !clear(of(s), boxes[i]))
      let meet = near
        .iter()
        .any(x => {
          let box = of(x)
          theirs
          .iter()
          .any(y => !clear(box, of(y)) && segment_distance(x, y) <= eps)
        })
      let holds = (a : Int32, b : Int32) => {
        let (p, q) = outlines[b][0]
        inside_outline(outlines[a], (p + q).scale(0.5))
      }
      if meet || holds(i, j) || holds(j, i) {
        out[i].push(j)
        out[j].push(i)
      }
    }
  }
  out
}
