// Curves drawn in tiny lines, read as the arcs and lines they follow. Ported from `trace_steps` of
// `crates/engine/src/cmd/board_import.rs`.

///|
/// Lines this short may be steps of a curve: some programs draw a round corner in hundreds.
const STEP : Double = 0.5

///|
/// How far steps may be from the arc or line they are read as.
const TRACE : Double = 0.05

///|
/// The most steps that one arc or line is read from. A longer curve becomes several: each more
/// step is checked against all before it.
const MAX_STEPS : Int32 = 2000

///|
/// The outline with each run of tiny lines as arcs and lines, whose ends stay where they are.
fn trace_steps(geoms : Array[Geom], said : Array[String]) -> Array[Geom] {
  let out = []
  let mut run : Array[Vec2] = []
  let mut steps = 0
  let mut made = 0
  let flush = () => {
    if run.length() > 1 {
      let before = out.length()
      trace(run, out)
      steps += run.length() - 1
      made += out.length() - before
    }
    run = []
  }
  for g in geoms {
    match g {
      Line(a, b) if a.dist(b) <= STEP => {
        if a.dist(b) <= 1.0e-9 {
          continue
        }
        if run.last() is Some(last) && last.dist(a) <= 1.0e-9 {
          run.push(b)
        } else {
          flush()
          run.append([a, b])
        }
      }
      _ => {
        flush()
        out.push(g)
      }
    }
  }
  flush()
  if made + 100 <= steps {
    said.push(
      "the board outline draws its curves in \{steps} short lines; they were read as the \{made} arcs and lines they trace, within \{mm(TRACE)} mm",
    )
  }
  out
}

///|
/// From each point on the longest arc, of three steps or more, or the longest line.
fn trace(points : Array[Vec2], out : Array[Geom]) -> Unit {
  let n = points.length()
  let mut i = 0
  while i + 1 < n {
    let most = Int32::min(n - 1, i + MAX_STEPS)
    let mut line = i + 1
    while line < most && on_line(points[i:line + 2]) {
      line += 1
    }
    let mut arc = None
    let mut end = i + 3
    while end <= most {
      guard on_arc(points[i:end + 1]) is Some(g) else { break }
      arc = Some((end, g))
      end += 1
    }
    match arc {
      Some((end, g)) if end > line => {
        out.push(g)
        i = end
      }
      _ => {
        out.push(Line(points[i], points[line]))
        i = line
      }
    }
  }
}

///|
fn on_line(points : ArrayView[Vec2]) -> Bool {
  let a = points[0]
  let b = points[points.length() - 1]
  points.iter().all(p => p.dist(on_segment(p, a, b)) <= TRACE)
}

///|
/// The arc through the first, middle and last point, when every point and every step's middle is
/// near it and the steps go one way round, less than a whole turn.
fn on_arc(points : ArrayView[Vec2]) -> Geom? {
  let n = points.length()
  let (a, m, b) = (points[0], points[n / 2], points[n - 1])
  let d = 2.0 * (m - a).cross(b - a)
  if d.abs() < 1.0e-12 {
    return None
  }
  let (u, w) = (m - a, b - a)
  let c = a +
    vec2(w.y * u.len2() - u.y * w.len2(), u.x * w.len2() - w.x * u.len2()).scale(
      1.0 / d,
    )
  let r = c.dist(a)
  if !(r.is_finite() && r < 1.0e4) {
    return None
  }
  let near = (p : Vec2) => (p.dist(c) - r).abs() <= TRACE
  let mut sweep = 0.0
  for i in 0..<(n - 1) {
    let (p, q) = (points[i], points[i + 1])
    if !near(q) || !near((p + q).scale(0.5)) {
      return None
    }
    let turn = @det.atan2((p - c).cross(q - c), (p - c).dot(q - c))
    if sweep != 0.0 && turn * sweep < 0.0 {
      return None
    }
    sweep += turn
  }
  if sweep.abs() >= WHOLE - 1.0e-6 {
    return None
  }
  Some(if sweep > 0.0 { Arc(c~, a~, b~) } else { Arc(c~, a=b, b=a) })
}
