// Ported from crates/doc/src/drawing/thread_lines.rs and crates/engine/src/drawing_view_threads.rs:
// a noted thread's lines in a view, as ISO 6410 draws them.
//
// The crest is the outside of a screw and the inside of a tapped hole, drawn as the part's edges
// are. The root is the other one, drawn thin: from the side two lines along the thread, from its
// end three quarters of a circle. A limit line goes across where the thread ends inside its wall.
// Seen at a slant a thread draws nothing. A root line lies inside its own body, so it is seen where
// the crest line beside it is; where the view drew no crest, it draws nothing.

///|
/// How near square or parallel to the view's normal a thread's axis is to be seen from its end or
/// from the side.
const THREAD_PARALLEL : Double = 1.0e-9

///|
/// A thread on a body: its axis, its span along it from `origin`, and its radii.
pub(all) struct ViewThread {
  origin : Vec3
  axis : Vec3
  start : Double
  end : Double
  /// The wall's radius, and the other one of the thread.
  crest : Double
  root : Double
  internal : Bool
}

///|
/// Those cut into the body draw their own edges and nothing more.
fn ViewThread::of(thread : @build.NotedThread) -> ViewThread? {
  if thread.modeled {
    return None
  }
  Some({
    origin: thread.origin,
    axis: thread.axis,
    start: thread.start,
    end: thread.end,
    crest: thread.crest,
    root: thread.root,
    internal: thread.internal,
  })
}

///|
/// A thread's lines on a view's plane.
priv struct ThreadLines {
  crest : Array[Seg2]
  root : Array[Seg2]
  limits : Array[Seg2]
}

///|
/// A run of a thread's line at one visibility, on paper.
pub(all) struct ThreadPiece {
  body : Int32
  reference : Bool
  /// A limit line, drawn as the part's edges are; a root line is thin.
  limit : Bool
  hidden : Bool
  seg : Seg2
}

///|
/// The thread where a body with this place has it.
fn ViewThread::placed(self : ViewThread, body : ViewBody) -> ViewThread {
  let (x, y, z) = body.rotation
  let turned = (v : Vec3) => x.scale(v.x) + y.scale(v.y) + z.scale(v.z)
  {
    ..self,
    origin: turned(self.origin) + body.translation,
    axis: turned(self.axis),
  }
}

///|
/// Numbers in range, a span that runs forward, and the root on its kind's side of the crest.
fn ViewThread::is_drawable(self : ViewThread) -> Bool {
  let p = self.origin
  let within = [p.x, p.y, p.z, self.start, self.end, self.crest, self.root]
    .iter()
    .all(v => finite(v) && v.abs() <= MAX_NUMBER)
  within &&
  self.start < self.end &&
  self.crest > 0.0 &&
  self.root > 0.0 &&
  (if self.internal { self.root > self.crest } else { self.root < self.crest })
}

///|
/// The thread's lines on the plane of `basis`, with limit lines at the ends asked for; nothing when
/// it is seen at a slant or can't be drawn.
fn ViewThread::lines(
  self : ViewThread,
  basis : Plane,
  limits : (Bool, Bool),
) -> ThreadLines? {
  guard plane_is_valid(basis) &&
    self.is_drawable() &&
    self.axis.normalized() is Some(axis) else {
    return None
  }
  let normal = basis.x.cross(basis.y)
  let on_plane = (along : Double) => {
    to_local(basis, self.origin + axis.scale(along))
  }
  if axis.cross(normal).len() <= THREAD_PARALLEL {
    let center = on_plane(self.start)
    let quarter = PI / 2.0
    return Some({
      crest: [Arc(center~, radius=self.crest, start=0.0, sweep=4.0 * quarter)],
      root: [Arc(center~, radius=self.root, start=quarter, sweep=3.0 * quarter)],
      limits: [],
    })
  }
  if axis.dot(normal).abs() > THREAD_PARALLEL {
    return None
  }
  let (from, to) = (on_plane(self.start), on_plane(self.end))
  guard (to - from).normalized() is Some(along) else { return None }
  let across = along.perp()
  let pair = (radius : Double) => {
    [-1.0, 1.0].map(side => {
      Seg2::Line(
        a=from + across.scale(side * radius),
        b=to + across.scale(side * radius),
      )
    })
  }
  let major = across.scale(fmax(self.crest, self.root))
  let at_ends : Array[Seg2] = []
  if limits.0 {
    at_ends.push(Line(a=from - major, b=from + major))
  }
  if limits.1 {
    at_ends.push(Line(a=to - major, b=to + major))
  }
  Some({ crest: pair(self.crest), root: pair(self.root), limits: at_ends, })
}

///|
/// A stretch of a crest the view drew: from `lo` to `hi` along it, in paper millimetres or in
/// radians round a circle.
priv struct Span {
  lo : Double
  hi : Double
  hidden : Bool
}

///|
/// The thread's root and limit lines in a view, given what the view drew of its body: each piece
/// whether it is a limit line and hidden, and its line on paper.
fn ViewThread::on_paper(
  self : ViewThread,
  frame : ViewFrame,
  drawn : Array[ViewPiece],
  near : Double,
) -> Array[(Bool, Bool, Seg2)] {
  guard self.lines(frame.basis, (false, false)) is Some(lines) &&
    finite(near) &&
    near >= 0.0 else {
    return []
  }
  let paper = (segs : Array[Seg2]) => segs.map(s => frame.seg_to_paper(s))
  match (paper(lines.crest), paper(lines.root)) {
    ([crest], [root]) => end_on(crest, root, drawn, near)
    ([crest_a, crest_b], [root_a, root_b]) => {
      let length = crest_a.length()
      let out = []
      let all : Array[Span] = []
      for pair in [(crest_a, root_a), (crest_b, root_b)] {
        let (crest, root) = pair
        guard (crest.end() - crest.start()).normalized() is Some(dir) else {
          return []
        }
        let spans : Array[Span] = []
        for piece in drawn {
          for seg in piece.path {
            // One no longer than `near` may be a chord of a curve that crosses the crest's line.
            if along_line(seg, crest.start(), dir, near) is Some((lo, hi)) &&
              hi - lo > near {
              spans.push({ lo, hi, hidden: piece.hidden, })
            }
          }
        }
        for run in runs(0.0, length, spans, near) {
          let (lo, hi, hidden) = run
          out.push(
            (
              false,
              hidden,
              Seg2::Line(
                a=root.start() + dir.scale(lo),
                b=root.start() + dir.scale(hi),
              ),
            ),
          )
        }
        all.append(spans)
      }
      let first = all
        .iter()
        .fold(init=@double.infinity, (m, s) => fmin(m, s.lo))
      let last = all
        .iter()
        .fold(init=@double.neg_infinity, (m, s) => fmax(m, s.hi))
      let inside = (first < -near, last > length + near)
      guard self.lines(frame.basis, inside) is Some(ends) else { return out }
      let at = []
      if inside.0 {
        at.push(0.0)
      }
      if inside.1 {
        at.push(length)
      }
      for k, t in at {
        if seen_at(all, t, near) is Some(hidden) {
          out.push((true, hidden, frame.seg_to_paper(ends.limits[k])))
        }
      }
      out
    }
    _ => []
  }
}

///|
/// From its end: the root's arc, cut where the visibility of the crest's circle changes.
fn end_on(
  crest : Seg2,
  root : Seg2,
  drawn : Array[ViewPiece],
  near : Double,
) -> Array[(Bool, Bool, Seg2)] {
  guard (crest, root)
    is (Arc(center~, radius~, ..), Arc(radius=root_radius, start~, sweep~, ..)) else {
    return []
  }
  let spans : Array[Span] = []
  for piece in drawn {
    for seg in piece.path {
      if round_circle(seg, center, radius, near) is Some((lo, turn)) {
        // A turn either way too, however the arc's angles are counted.
        for shift in [-TAU, 0.0, TAU] {
          spans.push({
            lo: lo + shift,
            hi: lo + turn + shift,
            hidden: piece.hidden,
          })
        }
      }
    }
  }
  runs(start, start + sweep, spans, near / radius).map(run => {
    let (lo, hi, hidden) = run
    (
      false,
      hidden,
      Seg2::Arc(center~, radius=root_radius, start=lo, sweep=hi - lo),
    )
  })
}

///|
/// Where a line runs round a circle, both its ends within `near` of it: its first angle and how far
/// it turns.
fn round_circle(
  seg : Seg2,
  center : Vec2,
  radius : Double,
  near : Double,
) -> (Double, Double)? {
  let on = (p : Vec2) => (p.dist(center) - radius).abs() <= near
  let (lo, turn) = match seg {
    Arc(center=c, radius=r, start~, sweep~) => {
      guard c.dist(center) <= near && (r - radius).abs() <= near else {
        return None
      }
      if sweep < 0.0 {
        (start + sweep, -sweep)
      } else {
        (start, sweep)
      }
    }
    Line(a~, b~) => {
      guard on(a) && on(b) else { return None }
      let (from, to) = ((a - center).angle(), (b - center).angle())
      let turn = rem_euclid(to - from + PI, TAU) - PI
      if turn < 0.0 {
        (to, -turn)
      } else {
        (from, turn)
      }
    }
    _ => return None
  }
  if finite(lo) && finite(turn) && turn > 0.0 {
    Some((rem_euclid(lo, TAU), fmin(turn, TAU)))
  } else {
    None
  }
}

///|
/// Where a straight line, both its ends within `near` of the line through `from` along `dir`, runs
/// along that.
fn along_line(
  seg : Seg2,
  from : Vec2,
  dir : Vec2,
  near : Double,
) -> (Double, Double)? {
  guard seg is Line(a~, b~) else { return None }
  let off = (p : Vec2) => cross2(p - from, dir).abs()
  guard off(a) <= near && off(b) <= near else { return None }
  let (ta, tb) = ((a - from).dot(dir), (b - from).dot(dir))
  if finite(ta) && finite(tb) {
    Some((fmin(ta, tb), fmax(ta, tb)))
  } else {
    None
  }
}

///|
/// The stretches from `lo` to `hi` that the spans cover, a visible span before a hidden one. Runs no
/// longer than `join` are left out, and those of one visibility that close to each other are one.
fn runs(
  lo : Double,
  hi : Double,
  spans : Array[Span],
  join : Double,
) -> Array[(Double, Double, Bool)] {
  let merged : Array[Span] = []
  for hidden in [false, true] {
    let own = spans.filter(s => s.hidden == hidden && s.hi > lo && s.lo < hi)
    own.sort_by((a, b) => a.lo.compare(b.lo))
    let first = merged.length()
    for span in own {
      if merged.length() > first &&
        merged.last() is Some(last) &&
        span.lo <= last.hi + join {
        merged[merged.length() - 1] = { ..last, hi: fmax(last.hi, span.hi), }
      } else {
        merged.push(span)
      }
    }
  }
  let cuts = [lo, hi]
  for s in merged {
    for t in [s.lo, s.hi] {
      if t > lo && t < hi {
        cuts.push(t)
      }
    }
  }
  cuts.sort()
  cuts.dedup()
  let out : Array[(Double, Double, Bool)] = []
  for k in 1..<cuts.length() {
    let (a, b) = (cuts[k - 1], cuts[k])
    let mid = 0.5 * (a + b)
    let over = merged.filter(s => s.lo <= mid && mid <= s.hi)
    if over.is_empty() || b - a <= join {
      continue
    }
    let hidden = over.iter().all(s => s.hidden)
    match out.last() {
      Some(last) if last.2 == hidden && a - last.1 <= join =>
        out[out.length() - 1] = (last.0, b, hidden)
      _ => out.push((a, b, hidden))
    }
  }
  out
}

///|
/// Whether the crest is hidden at `t`; nothing where it isn't drawn.
fn seen_at(spans : Array[Span], t : Double, near : Double) -> Bool? {
  let at = spans.filter(s => s.lo - near <= t && t <= s.hi + near)
  if at.is_empty() {
    None
  } else {
    Some(at.iter().all(s => s.hidden))
  }
}

///|
/// The noted threads of `bodies` beside the lines a view drew of each.
fn threads_in_view(
  bodies : Array[ViewBody],
  frame : ViewFrame,
  lines : Array[ViewLine],
  chord : Double,
) -> Array[ThreadPiece] {
  let factor = frame.scale.factor()
  let model_chord = chord / factor
  let out = []
  for i, body in bodies {
    if body.threads.is_empty() {
      continue
    }
    let drawn = []
    for line in lines {
      if line.body == i {
        drawn.append(line.pieces)
      }
    }
    for thread in body.threads {
      // The crest's lines lie off it by up to the sag of its chords.
      let near = (2.0 * model_chord + fmax(thread.crest, thread.root) * 1.0e-9) *
        factor
      for piece in thread.placed(body).on_paper(frame, drawn, near) {
        let (limit, hidden, seg) = piece
        out.push({ body: i, reference: body.reference, limit, hidden, seg, })
      }
    }
  }
  out
}
