// The proof that a trimmed offset does not meet itself but at the nodes its pieces
// share. Ported from `Prim`, `apart` and `pairs_apart` in
// `crates/sketch/src/freeform_offset/trim.rs`.

///|
/// A piece of the result, with a convex hull that contains it.
priv enum Prim {
  Cubic(Cubic)
  /// An arc of at most a quarter turn, with its exact end nodes.
  Arc(
    center~ : @values.Vec2,
    radius~ : Double,
    start~ : Double,
    sweep~ : Double,
    p0~ : @values.Vec2,
    p1~ : @values.Vec2,
  )
}

///|
fn Prim::hull(self : Prim) -> Array[@values.Vec2] {
  match self {
    Cubic(c) => c.points()
    Arc(center~, radius~, start~, sweep~, p0~, p1~) => {
      // The tangents at the ends meet at the apex. A little slack covers the nodes'
      // rounding off the exact circle.
      let half = sweep / 2.0
      let out = radius / @det.cos(half) * (1.0 + 1.0e-9) + 1.0e-9
      [p0, center + from_angle(start + half).scale(out), p1]
    }
  }
}

///|
fn Cubic::halves(self : Cubic) -> (Cubic, Cubic) {
  let ab = self.p0.lerp(self.p1, 0.5)
  let bc = self.p1.lerp(self.p2, 0.5)
  let cd = self.p2.lerp(self.p3, 0.5)
  let abc = ab.lerp(bc, 0.5)
  let bcd = bc.lerp(cd, 0.5)
  let m = abc.lerp(bcd, 0.5)
  (
    { p0: self.p0, p1: ab, p2: abc, p3: m, },
    { p0: m, p1: bcd, p2: cd, p3: self.p3, },
  )
}

///|
fn Prim::halves(self : Prim) -> (Prim, Prim) {
  match self {
    Cubic(c) => {
      let (a, b) = c.halves()
      (Cubic(a), Cubic(b))
    }
    Arc(center~, radius~, start~, sweep~, p0~, p1~) => {
      let half = sweep / 2.0
      let mid = center + from_angle(start + half).scale(radius)
      (
        Arc(center~, radius~, start~, sweep=half, p0~, p1=mid),
        Arc(center~, radius~, start=start + half, sweep=half, p0=mid, p1~),
      )
    }
  }
}

///|
/// Whether the piece surely does not cross itself.
fn Prim::locally_simple(self : Prim) -> Bool {
  match self {
    Cubic(c) => {
      let chord = c.p3 - c.p0
      [c.p1 - c.p0, c.p2 - c.p1, c.p3 - c.p2].all(d => d.dot(chord) > 1.0e-18)
    }
    Arc(sweep~, ..) => sweep.abs() <= PI / 2.0 + 1.0e-12
  }
}

///|
/// What proving pieces apart may still take, and how many times two were compared.
priv struct PairWork {
  mut left : Int32
  calls : Ref[Int32]
}

///|
/// Whether the projections of two hulls on `n` do not meet.
fn apart_on(
  a : Array[@values.Vec2],
  b : Array[@values.Vec2],
  n : @values.Vec2,
) -> Bool {
  let range = (h : Array[@values.Vec2]) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for p in h {
      let x = p.dot(n)
      lo = fmin(lo, x)
      hi = fmax(hi, x)
    }
    (lo, hi)
  }
  let (alo, ahi) = range(a)
  let (blo, bhi) = range(b)
  ahi < blo || bhi < alo
}

///|
/// Whether a line through the node `x` tells two hulls that both end there apart; `None`
/// when a piece closes a loop on itself at the node.
fn separated_at(
  a : Array[@values.Vec2],
  b : Array[@values.Vec2],
  x : @values.Vec2,
) -> Bool? {
  let oa = a.filter(p => p != x)
  let ob = b.filter(p => p != x)
  if oa.length() + 1 < a.length() ||
    ob.length() + 1 < b.length() ||
    oa.is_empty() ||
    ob.is_empty() {
    return None
  }
  let leg = (o : Array[@values.Vec2]) => {
    o.fold(init=@values.vec2_zero, (s, p) => s + (p - x)).normalized()
  }
  let near = (h : Array[@values.Vec2]) => {
    let next = if h[0] == x { h[1] } else { h[h.length() - 2] }
    (next - x).normalized()
  }
  let scale = 1.0e-12 * (1.0 + x.len())
  let separates = (to_a : @values.Vec2?, to_b : @values.Vec2?) => {
    to_a is Some(u) &&
    to_b is Some(w) &&
    (w - u).normalized() is Some(n) &&
    oa.all(p => (p - x).dot(n) < -scale) &&
    ob.all(p => (p - x).dot(n) > scale)
  }
  Some(separates(leg(oa), leg(ob)) || separates(near(a), near(b)))
}

///|
/// Whether two pieces meet nowhere but at the one node they share, if they do: shown by
/// boxes, by axes along the chords and by a line through the shared node, halving the
/// larger piece where those do not tell yet.
fn apart(a : Prim, b : Prim, work : PairWork, depth~ : Int32 = 0) -> Bool {
  work.calls.val += 1
  if work.left == 0 {
    return false
  }
  work.left -= 1
  let (ha, hb) = (a.hull(), b.hull())
  let (a0, a1) = (ha[0], ha[ha.length() - 1])
  let (b0, b1) = (hb[0], hb[hb.length() - 1])
  let ends_b = p => p == b0 || p == b1
  let shared = if ends_b(a0) {
    Some(a0)
  } else if ends_b(a1) {
    Some(a1)
  } else {
    None
  }
  let (box_a, box_b) = (Corners::around(ha), Corners::around(hb))
  match shared {
    None =>
      if !box_a.overlaps(box_b) ||
        apart_on(ha, hb, (a1 - a0).perp()) ||
        apart_on(ha, hb, (b1 - b0).perp()) {
        return true
      }
    Some(x) =>
      match separated_at(ha, hb, x) {
        None => return false
        Some(true) => return true
        Some(false) => ()
      }
  }
  if depth >= 14 {
    return false
  }
  // A half that no longer holds the shared node is compared plainly.
  let depth = depth + 1
  if (box_a.hi - box_a.lo).len() >= (box_b.hi - box_b.lo).len() {
    let (p, q) = a.halves()
    apart(p, b, work, depth~) && apart(q, b, work, depth~)
  } else {
    let (p, q) = b.halves()
    apart(a, p, work, depth~) && apart(a, q, work, depth~)
  }
}

///|
fn pair_limit() -> SketchError {
  Invalid("trimmed offset certificate work limit exceeded")
}

///|
/// Refuse unless every two pieces are `apart`, tried in order within the work left.
fn pairs_apart(
  prims : Array[Prim],
  work : PairWork,
  tested~ : Ref[Int32] = Ref(0),
) -> Unit raise SketchError {
  let check = (i, j) => {
    if !apart(prims[i], prims[j], work) {
      if work.left == 0 {
        raise pair_limit()
      }
      raise SketchError::Invalid(
        "trimmed offset self-intersection or ambiguous close contact",
      )
    }
  }
  // Two pieces whose boxes are apart share no node and take one unit of work. The sweep
  // passes over them and only spends it. With more pairs than the budget the scan fails
  // within it anyway, and runs pair by pair, as it does with boxes that are not finite.
  let n = prims.length()
  let pairs = n.to_int64() * (n.to_int64() - 1L) / 2L
  let rows = if pairs <= work.left.to_int64() {
    overlapping_boxes(prims.map(p => Corners::around(p.hull())), tested)
  } else {
    None
  }
  guard rows is Some(rows) else {
    for i in 0..<n {
      for j in (i + 1)..<n {
        check(i, j)
      }
    }
    return
  }
  let skip = count => {
    if count > work.left {
      raise pair_limit()
    }
    work.left -= count
  }
  for i, row in rows {
    // The first pair of this row not accounted for yet.
    let mut next = i + 1
    for j in row {
      if j > i {
        skip(j - next)
        check(i, j)
        next = j + 1
      }
    }
    skip(n - next)
  }
}
