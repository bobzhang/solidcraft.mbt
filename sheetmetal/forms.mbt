// The forms a curve of the flat can have. Curves that join smoothly in one form are one wall
// (`runs_of`), so those of different edges of a body are kept in different forms.

///|
/// The control points of a curve that is a Bezier curve.
fn bezier_of(s : @values.Seg2) -> Array[@values.Vec2]? {
  match s {
    Cubic(p0~, p1~, p2~, p3~) => Some([p0, p1, p2, p3])
    Conic(a~, apex~, b~, w~) if (w - 1.0).abs() <= SAME => Some([a, apex, b])
    Bezier(ps) if ps.length() >= 2 => Some(ps)
    _ => None
  }
}

///|
/// The same curve with one control point more.
fn raised(p : Array[@values.Vec2]) -> Array[@values.Vec2] {
  let n = p.length()
  Array::makei(n + 1, i => {
    if i == 0 {
      p[0]
    } else if i == n {
      p[n - 1]
    } else {
      let x = i.to_double() / n.to_double()
      p[i - 1].scale(x) + p[i].scale(1.0 - x)
    }
  })
}

///|
/// `s` in its plainest form: a cubic or a conic where it is one.
fn plainly(s : @values.Seg2) -> @values.Seg2 {
  guard s is Bezier(ps) else { return s }
  let is_raised = (less : Array[@values.Vec2]) => {
    raised(less).iter().zip(ps.iter()).all(x => x.0.dist2(x.1) <= 1.0e-12)
  }
  match ps {
    [p0, p1, _, p3, p4] => {
      let near = (p1.scale(4.0) - p0).scale(1.0 / 3.0)
      let far = (p3.scale(4.0) - p4).scale(1.0 / 3.0)
      if is_raised([p0, near, far, p4]) {
        plainly(Bezier([p0, near, far, p4]))
      } else {
        s
      }
    }
    [a, p1, p2, b] => {
      let apex = (p1.scale(3.0) - a).scale(0.5)
      if is_raised([a, apex, b]) {
        Conic(a~, apex~, b~, w=1.0)
      } else {
        Cubic(p0=a, p1~, p2~, p3=b)
      }
    }
    [a, apex, b] => Conic(a~, apex~, b~, w=1.0)
    _ => s
  }
}

///|
/// Whether `b` goes on from `a` with no corner.
fn goes_on(a : @values.Seg2, b : @values.Seg2) -> Bool {
  a.end_tangent().dot2(b.start_tangent()) > 1.0 - 1.0e-9
}

///|
/// The edges round a loop, each the curves it is made of, in forms that keep each edge a wall of
/// its own where it goes on smoothly from the one before.
fn kept_apart(edges : Array[Array[@values.Seg2]]) -> Array[Array[@values.Seg2]] {
  let n = edges.length()
  let forms : Array[Int32] = []
  let smooth = (i : Int32) => {
    match (edges[(i + n - 1) % n].last(), edges[i].get(0)) {
      (Some(a), Some(b)) =>
        !(a is (Line(..) | Arc(..))) &&
        !(b is (Line(..) | Arc(..))) &&
        goes_on(a, b)
      _ => false
    }
  }
  for i in 0..<n {
    let mut form = 0
    if n > 1 {
      let taken = []
      if i > 0 && smooth(i) {
        taken.push(forms[i - 1])
      }
      if i == n - 1 && smooth(0) {
        taken.push(forms[0])
      }
      while taken.contains(form) {
        form += 1
      }
    }
    forms.push(form)
  }
  Array::makei(n, i => {
    edges[i].map(s => {
      guard forms[i] > 0 && bezier_of(s) is Some(ps) else { return s }
      let times = if s is Bezier(_) { forms[i] } else { forms[i] - 1 }
      let mut ps = ps
      for _ in 0..<times {
        ps = raised(ps)
      }
      Bezier(ps)
    })
  })
}

///|
/// The region with every curve in its plainest form: what goes on smoothly is one wall again.
fn joined_up(r : @values.Region2) -> @values.Region2 {
  let plain = (l : @values.Loop2) => {
    ({ segs: l.segs.map(plainly), } : @values.Loop2)
  }
  { outer: plain(r.outer), holes: r.holes.map(plain), }
}
