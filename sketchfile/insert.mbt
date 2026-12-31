// Ported from crates/engine/src/cmd/sketch_import.rs (`sketch.insert_dxf`, `sketch.insert_svg`) and,
// for what reaches the sketch, crates/io/src/sketch2d.rs.

///|
/// The most a drawing may be simplified by, in millimetres.
const MOST_SIMPLIFY : Double = 100.0

///|
/// Ends of a drawing closer than this meet, unless another distance is asked for (mm).
pub const JOINED : Double = 1.0e-4

///|
/// A drawing as it was read: what it holds, the box round it, and what reading it left out or
/// changed.
pub struct Drawing {
  geoms : Array[Geom]
  lo : Vec2
  hi : Vec2
  /// The sheet of an SVG that says how large it is.
  sheet : (Vec2, Vec2)?
  warnings : Array[String]
  /// The drawing with its long splines thinned, for when they don't fit a sketch whole.
  priv thinned : () -> Array[Geom]?
}

///|
/// How large to insert a drawing.
#derive(Eq, @debug.Debug)
pub(all) enum Size {
  Factor(Double)
  Width(Double)
  Height(Double)
}

///|
/// Where and how to insert a drawing.
pub(all) struct Placing {
  /// Where the file's origin goes, or its middle when `centred`.
  at : Vec2
  /// Counter-clockwise, in radians.
  angle : Double
  size : Size
  centred : Bool
  /// Take the middle and the size from an SVG's sheet, not from what is drawn.
  sheet : Bool
  /// Ends closer than this become one point (mm).
  tolerance : Double
  /// Follow lines with fewer ones that stay this near (mm of the drawing); 0 as it is drawn.
  simplify : Double
  /// Make the curves a group that keeps its shape.
  group : Bool
  /// Fix every point.
  fixed : Bool
}

///|
/// What was inserted.
pub struct Inserted {
  /// The curves by their ids.
  curves : Array[String]
  /// The texts, placed, which are links of the sketch to make.
  texts : Array[Geom]
  /// How many points were fixed.
  fixed : Int32
  group : @sketch.GroupMade?
  warnings : Array[String]
}

///|
fn finite(p : Vec2) -> Bool {
  p.is_finite()
}

///|
/// The centre nearest `c` of an arc through `a` and `b`.
fn bisector_centre(a : Vec2, b : Vec2, c : Vec2) -> Vec2 {
  let chord = b - a
  let length = @det.hypot(chord.x, chord.y)
  if !finite(c) || !(length > 1.0e-9) || length.is_inf() {
    return c
  }
  let middle = vec2((a.x + b.x) * 0.5, (a.y + b.y) * 0.5)
  let n = vec2(-(chord.y / length), chord.x / length)
  let along = n.x * (c.x - middle.x) + n.y * (c.y - middle.y)
  let centre = vec2(middle.x + n.x * along, middle.y + n.y * along)
  if finite(centre) {
    centre
  } else {
    c
  }
}

///|
/// At most as many of the points as a spline has, evenly over all with the last one, so that a
/// loop stays closed.
fn thinned(points : Array[Vec2]) -> Array[Vec2] {
  let cap = @sketch.MAX_SPLINE_POINTS
  let n = points.length()
  if n <= cap {
    points
  } else {
    Array::makei(cap, k => points[(k * (n - 1) + (cap - 1) / 2) / (cap - 1)])
  }
}

///|
/// Add a drawing's things to a sketch, `f` placing its points and `k` scaling its lengths. Ends
/// within `q` become one point. The curves, and the texts, which are only placed.
pub fn add_geometry(
  sk : Sketch,
  geoms : ArrayView[Geom],
  f : (Vec2) -> Vec2,
  k : Double,
  q : Double,
) -> (Array[Int32], Array[Geom]) raise @sketch.SketchError {
  let batch = sk.batch()
  let cells : Map[(Double, Double), Array[Int32]] = Map([])
  let end = (p : Vec2) => {
    let p = f(p)
    let (x, y) = ((p.x / q).floor(), (p.y / q).floor())
    for dx in [-1.0, 0.0, 1.0] {
      for dy in [-1.0, 0.0, 1.0] {
        if cells.get((x + dx, y + dy)) is Some(near) {
          for i in near {
            if sk.points[i].pos.dist(p) <= q {
              return i
            }
          }
        }
      }
    }
    let i = batch.add_point(p)
    match cells.get((x, y)) {
      Some(cell) => cell.push(i)
      None => cells[(x, y)] = [i]
    }
    i
  }
  let spline = (points : Array[Vec2], control : Bool, degree : Int32) => {
    let pts = []
    for p in thinned(points) {
      let i = end(p)
      if !(pts.last() is Some(last) && last == i) {
        pts.push(i)
      }
    }
    if pts.length() < 2 {
      return None
    }
    Some(
      @sketch.CurveKind::Spline(
        pts~,
        control~,
        degree~,
        periodic=false,
        nurbs=None,
        handles=[],
      ),
    )
  }
  let curves = []
  let texts = []
  for g in geoms {
    let made : @sketch.CurveKind? = match g {
      Point(p) => {
        end(p) |> ignore
        None
      }
      Line(a, b) => {
        let a = end(a)
        let b = end(b)
        if a == b {
          None
        } else {
          Some(Line(a~, b~))
        }
      }
      Circle(c, r) => Some(Circle(c=batch.add_point(f(c)), r=r * k))
      Arc(c~, a~, b~) => {
        let ia = end(a)
        let ib = end(b)
        let c = f(c)
        if ia == ib || !(c.dist(f(a)) > 1.0e-12) {
          None
        } else {
          // An end that joined another moved a little: the centre stays as far from both.
          let pa = sk.points[ia].pos
          let c = bisector_centre(pa, sk.points[ib].pos, c)
          if c.dist(pa) > 1.0e-12 {
            Some(Arc(c=batch.add_point(c), a=ia, b=ib))
          } else {
            None
          }
        }
      }
      Ellipse(c~, major~, minor~) => {
        let (c, major) = (f(c), f(major))
        if c.dist(major) > 1.0e-12 {
          let c = batch.add_point(c)
          Some(Ellipse(c~, m=batch.add_point(major), r=minor * k))
        } else {
          None
        }
      }
      Spline(points~, control~, degree~) => spline(points, control, degree)
      Nurbs(points~, degree~, knots~, weights~) => {
        let own : @sketch.Nurbs = { knots, weights, }
        let n = points.length()
        let holds = n >= 2 &&
          (try {
            own.check(n, degree)
            true
          } catch {
            _ => false
          })
        if holds {
          // Only its ends join other curves: the knots count the points between.
          let pts = [end(points[0])]
          for p in points[1:n - 1] {
            pts.push(batch.add_point(f(p)))
          }
          pts.push(end(points[n - 1]))
          Some(
            Spline(
              pts~,
              control=true,
              degree~,
              periodic=false,
              nurbs=Some(own),
              handles=[],
            ),
          )
        } else {
          spline(points, true, degree)
        }
      }
      Conic(a~, apex~, b~, rho~) => {
        let a = end(a)
        let b = end(b)
        let apex = f(apex)
        if a != b &&
          apex.dist(sk.points[a].pos) > 1.0e-12 &&
          apex.dist(sk.points[b].pos) > 1.0e-12 {
          Some(Conic(a~, b~, apex=batch.add_point(apex), rho~))
        } else {
          None
        }
      }
      Text(text~, at~, height~, angle~) => {
        texts.push(Geom::Text(text~, at=f(at), height=height * k, angle~))
        None
      }
    }
    if made is Some(kind) {
      let curve : Int32? = Some(batch.add_curve(kind)) catch {
        // A full sketch would leave a part of the drawing out.
        TooLarge as e => raise e
        // One that is no curve, a circle without a radius, is left out.
        _ => None
      }
      if curve is Some(c) {
        curves.push(c)
      }
    }
  }
  (curves, texts)
}

///|
/// The points a sketch draws a free curve through; none when it doesn't take the curve.
fn drawn_points(g : Geom) -> Array[Vec2] {
  let sk = Sketch::new()
  let (made, _) = add_geometry(sk, [g], p => p, 1.0, 1.0e-9) catch {
    _ => return []
  }
  let out = []
  for c in made {
    out.append(sk.polyline(c))
  }
  out
}

///|
/// The box round a drawing, as a sketch draws it.
pub fn bounds_of(geoms : Array[Geom]) -> (Vec2, Vec2)? {
  let mut lo = vec2(@double.infinity, @double.infinity)
  let mut hi = vec2(@double.neg_infinity, @double.neg_infinity)
  let mut any = false
  let least = (a : Double, b : Double) => {
    if a.is_nan() || b < a {
      b
    } else {
      a
    }
  }
  let most = (a : Double, b : Double) => if a.is_nan() || b > a { b } else { a }
  let see = (p : Vec2) => {
    if any {
      lo = vec2(least(lo.x, p.x), least(lo.y, p.y))
      hi = vec2(most(hi.x, p.x), most(hi.y, p.y))
    } else {
      lo = p
      hi = p
      any = true
    }
  }
  let square = (c : Vec2, r : Double) => {
    see(c + vec2(r, r))
    see(c - vec2(r, r))
  }
  let free = (g : Geom, otherwise : () -> Unit) => {
    let points = drawn_points(g)
    if points.is_empty() {
      otherwise()
    } else {
      points.each(see)
    }
  }
  for g in geoms {
    match g {
      Point(p) => see(p)
      Line(a, b) => {
        see(a)
        see(b)
      }
      Circle(c, r) => square(c, r)
      Arc(c~, a~, b~) => {
        let r = c.dist(a)
        let from = (a - c).angle()
        let mut to = (b - c).angle()
        while to <= from {
          to += TAU
        }
        see(a)
        see(b)
        for q in 0..<4 {
          let mut d = q.to_double() * (PI / 2.0)
          while d < from {
            d += TAU
          }
          if d < to {
            let (sin, cos) = @det.sin_cos(d)
            see(c + vec2(cos, sin).scale(r))
          }
        }
      }
      Ellipse(c~, major~, minor~) =>
        free(g, () => {
          let r = c.dist(major)
          square(c, if r > minor { r } else { minor })
        })
      Spline(points~, ..) | Nurbs(points~, ..) =>
        free(g, () => points.each(see))
      Conic(a~, apex~, b~, rho~) =>
        if rho > 0.0 && rho < 1.0 {
          let seg : Seg2 = Conic(a~, apex~, b~, w=rho / (1.0 - rho))
          for i in 0..<=64 {
            see(seg.point_at(i.to_double() / 64.0))
          }
        } else {
          see(a)
          see(apex)
          see(b)
        }
      Text(at~, ..) => see(at)
    }
  }
  if any && finite(lo) && finite(hi) {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// Kinds of entities with how many of each: `2 HATCH and 1 SOLID`.
fn entity_list(kinds : Array[(String, Int32)]) -> String {
  let parts = kinds.map(k => "\{k.1} \{k.0}")
  match parts {
    [.. rest, last] if !rest.is_empty() => "\{rest.join(", ")} and \{last}"
    _ => parts.join("")
  }
}

///|
/// Why long splines were thinned: the drawing couldn't be read or added with them whole.
fn thinned_note(done : String, why : String) -> String {
  "the drawing could not be \{done} with its long SPLINEs kept whole (\{why}), so each SPLINE with more than 500 control points was thinned to 500, as before"
}

///|
/// Read a DXF file; `name` is what its refusals call it.
pub fn read_dxf(text : String, name~ : String = "DXF") -> Drawing raise Refused {
  let warnings = []
  let noted = (read : @dxf.Read) => {
    if !read.left_out.is_empty() {
      warnings.push(
        "\{entity_list(read.left_out)} entities are not read (a flat import takes lines, arcs, circles, polylines, ellipses, splines, points and text in model space)",
      )
    }
    read.geoms
  }
  let thinned = () => {
    Some(@dxf.read(text, split_long=false)) catch {
      _ => None
    }
  }
  let geoms = noted(@dxf.read(text)) catch {
    Invalid(why) =>
      // Long splines kept whole can be too much for the reader, thinned ones not.
      match thinned() {
        Some(read) => {
          let geoms = noted(read)
          warnings.push(thinned_note("read", why))
          geoms
        }
        None => raise Refused("\{name}: \{why}")
      }
  }
  guard bounds_of(geoms) is Some((lo, hi)) else {
    raise Refused("\{name}: the DXF has no entities SolidCraft reads")
  }
  {
    geoms,
    lo,
    hi,
    sheet: None,
    warnings,
    thinned: () => thinned().map(read => read.geoms),
  }
}

///|
/// Read an SVG file; `name` is what its refusals call it, `dpi` how many of its pixels are an
/// inch, from 1 to 10000.
pub fn read_svg(
  file : BytesView,
  name~ : String = "SVG",
  dpi~ : Double = @svg.DPI,
) -> Drawing raise Refused {
  if !(dpi >= 1.0 && dpi <= 10000.0) {
    raise Refused("`dpi` must be a number from 1 to 10000 (dots per inch)")
  }
  let (text, read) = try {
    let text = @svg.text_of(file)
    (text, @svg.read(text, dpi~))
  } catch {
    Invalid(why) => raise Refused("\{name}: \{why}")
  }
  guard bounds_of(read.geoms) is Some((lo, hi)) else {
    raise Refused("\{name}: \{@svg.nothing_drawn(text)}")
  }
  {
    geoms: read.geoms,
    lo,
    hi,
    sheet: read.sheet,
    warnings: read.warnings,
    thinned: () => None,
  }
}

///|
/// Runs of lines that meet, followed by fewer ones within `tolerance`; everything else as it
/// is. False when a run was too long to follow and stayed as drawn.
fn simplify_lines(
  geoms : Array[Geom],
  tolerance : Double,
  join : Double,
) -> (Array[Geom], Bool) {
  let out = []
  if !(tolerance > 0.0) || tolerance.is_inf() {
    return (geoms, true)
  }
  let mut whole = true
  let mut run : Array[Vec2] = []
  let flush = () => {
    if run.length() >= 2 {
      let (kept, done) = simplified(run, tolerance)
      whole = whole && done
      for i in 1..<kept.length() {
        out.push(Geom::Line(kept[i - 1], kept[i]))
      }
    }
    run = []
  }
  for g in geoms {
    if g is Line(a, b) {
      if run.last() is Some(end) && !(end.dist(a) <= join) {
        flush()
      }
      if run.is_empty() {
        run.push(a)
      }
      run.push(b)
    } else {
      flush()
      out.push(g)
    }
  }
  flush()
  (out, whole)
}

///|
/// The points that keep their outline within `tolerance`, by Douglas and Peucker's method; all
/// of them, and false, when that takes too long.
fn simplified(points : Array[Vec2], tolerance : Double) -> (Array[Vec2], Bool) {
  let n = points.length()
  if n <= 2 {
    return (points, true)
  }
  let keep = Array::make(n, false)
  keep[0] = true
  keep[n - 1] = true
  let left = [(0, n - 1)]
  let budget = n.to_int64() * 64L + 100000L
  let mut work = 0L
  while left.pop() is Some((i, j)) {
    if j <= i + 1 {
      continue
    }
    let edge : Seg2 = Line(a=points[i], b=points[j])
    let mut farthest = 0.0
    let mut at = i
    for k in (i + 1)..<j {
      let p = points[k]
      let d = edge.point_at(edge.closest_param(p)).dist(p)
      if d > farthest {
        farthest = d
        at = k
      }
    }
    work += (j - i - 1).to_int64()
    if farthest > tolerance {
      keep[at] = true
      left.push((i, at))
      left.push((at, j))
    }
    if work > budget {
      return (points, false)
    }
  }
  let kept = []
  for i, p in points {
    if keep[i] {
      kept.push(p)
    }
  }
  (kept, true)
}

///|
/// The larger side of what is drawn.
fn Drawing::span(self : Drawing) -> Double {
  let (w, h) = (self.hi.x - self.lo.x, self.hi.y - self.lo.y)
  if w > h {
    w
  } else {
    h
  }
}

///|
/// The smallest distance to simplify by, to 0.01 mm, at which the drawing fits an empty sketch:
/// 0 when it does as it is, `None` when none does.
pub fn Drawing::fitting(self : Drawing) -> Double? {
  let most = self.span() * 0.01
  let cap = if most < MOST_SIMPLIFY { most } else { MOST_SIMPLIFY }
  if !(cap > 0.0) {
    return None
  }
  let fits = (d : Double) => {
    let geoms = simplify_lines(self.geoms, d, JOINED).0
    if geoms.length() > @sketch.max_points() {
      return false
    }
    try {
      add_geometry(Sketch::new(), geoms, p => p, 1.0, JOINED) |> ignore
      true
    } catch {
      _ => false
    }
  }
  if fits(0.0) {
    return Some(0.0)
  }
  if !fits(cap) {
    return None
  }
  let mut no = 0.0
  let mut yes = cap
  for _ in 0..<40 {
    if yes - no <= 0.005 {
      break
    }
    let middle = ((no + yes) / 2.0 * 100.0).ceil() / 100.0
    if middle <= no || middle >= yes {
      break
    }
    if fits(middle) {
      yes = middle
    } else {
      no = middle
    }
  }
  Some(if cap >= 0.01 { (yes * 100.0).ceil() / 100.0 } else { yes })
}

///|
/// Insert a drawing into a sketch, which stays as it was when it is refused. The sketch is not
/// solved here, and the texts are for the caller to set.
pub fn insert(
  sk : Sketch,
  drawing : Drawing,
  placing : Placing,
) -> Inserted raise Refused {
  let warnings = drawing.warnings.copy()
  let (lo, hi) = if placing.sheet {
    guard drawing.sheet is Some(sheet) else {
      raise Refused("the SVG has no viewBox or width and height to size by")
    }
    sheet
  } else {
    (drawing.lo, drawing.hi)
  }
  let sized = (name : String, want : Double, have : Double) => {
    if !(want > 0.0) || want.is_inf() {
      raise Refused("`\{name}` must be a positive number (mm)")
    }
    if !(have > 1.0e-9) {
      raise Refused("the drawing has no \{name} to size")
    }
    want / have
  }
  let k = match placing.size {
    Factor(k) => k
    Width(w) => sized("width", w, hi.x - lo.x)
    Height(h) => sized("height", h, hi.y - lo.y)
  }
  let k = if k > 1.0e-9 && k < 1.0e6 { k } else { 1.0 }
  let pivot = if placing.centred {
    (lo + hi).scale(0.5)
  } else {
    vec2(0.0, 0.0)
  }
  let (sin, cos) = @det.sin_cos(placing.angle)
  let f = (p : Vec2) => {
    let (x, y) = ((p.x - pivot.x) * k, (p.y - pivot.y) * k)
    vec2(x * cos - y * sin, x * sin + y * cos) + placing.at
  }
  let clamp = (v : Double, lo : Double, hi : Double) => {
    if v < lo {
      lo
    } else if v > hi {
      hi
    } else {
      v
    }
  }
  let tolerance = if placing.tolerance > 0.0 && !placing.tolerance.is_inf() {
    clamp(placing.tolerance, 1.0e-9, 10.0)
  } else {
    JOINED
  }
  // Never more than a hundredth of the drawing, which would leave little of it.
  let most = drawing.span() * 0.01
  let simplify = if placing.simplify > 0.0 {
    let wanted = clamp(placing.simplify, 0.0, MOST_SIMPLIFY)
    if wanted < most {
      wanted
    } else {
      most
    }
  } else {
    0.0
  }
  let ready = (geoms : Array[Geom]) => {
    simplify_lines(geoms, simplify, tolerance / k)
  }
  let place = (geoms : Array[Geom]) => {
    placed(sk, geoms, f, k, tolerance, placing)
  }
  let (geoms, whole) = ready(drawing.geoms)
  if !whole {
    warnings.push(
      "part of the drawing has too many edges to simplify within the time allowed; that part was inserted as drawn",
    )
  }
  let made = place(geoms) catch {
    Refused(why) as e => {
      // Nothing that fits with its long splines thinned is refused.
      guard (drawing.thinned)() is Some(thin) else { raise e }
      let thin = ready(thin).0
      if thin == geoms {
        raise e
      }
      let made = place(thin)
      warnings.push(thinned_note("added", why))
      made
    }
  }
  let (curves, texts, fixed, group) = made
  if placing.group && group is None {
    warnings.push(
      "the drawing has no curves to make a group of; nothing was made a group",
    )
  }
  { curves, texts, fixed, group, warnings, }
}

///|
/// Add what is drawn to the sketch, as a group and fixed as asked.
fn placed(
  sketch : Sketch,
  geoms : Array[Geom],
  f : (Vec2) -> Vec2,
  k : Double,
  tolerance : Double,
  placing : Placing,
) -> (Array[String], Array[Geom], Int32, @sketch.GroupMade?) raise Refused {
  let limit = @sketch.max_points()
  if geoms.length() + (if placing.group { 2 } else { 0 }) > limit {
    let axis = if placing.group { " and a group's axis" } else { "" }
    raise Refused(
      "the drawing has \{geoms.length()} curves\{axis}, and a sketch takes at most \{limit} points or curves: insert it with `simplify` (mm, the Simplify field) so the drawing is followed with fewer edges, split it across sketches or raise Preferences > Sketch > Largest sketch (up to \{@sketch.CEILING_POINTS}); changing scale does not reduce how many curves it has",
    )
  }
  let sk = sketch.copy()
  let first = sk.points.length()
  try {
    let (curves, texts) = add_geometry(sk, geoms, f, k, tolerance)
    let added = sk.points.length()
    let ids = curves.map(c => sk.curves[c].id)
    let group = if placing.group && !ids.is_empty() {
      if sk.points.length() + 2 > limit ||
        sk.curves.length() + 1 > @sketch.max_curves() {
        raise Refused(
          "the drawing fills the sketch (\{limit} points, \{@sketch.max_curves()} curves at most), which leaves no room for a group's axis line: insert it without Insert as group (`group`), with Simplify, or raise Preferences > Sketch > Largest sketch",
        )
      }
      Some(sk.make_group_at(ids, Fixed, placing.at, placing.angle))
    } else {
      None
    }
    let to_fix = []
    if placing.fixed {
      let held : Set[String] = Set([])
      if group is Some(made) {
        // A group is held by its axis, with the points that no member has.
        guard sk.curves.iter().find_first(c => c.id == made.axis)
          is Some({ kind: Line(a~, b~), .. }) else {
          raise Refused("the group has no axis to fix")
        }
        to_fix.push(a)
        to_fix.push(b)
        if sk.groups.iter().find_first(g => g.id == made.group) is Some(members) {
          for p in members.points {
            held.insert(p.0)
          }
        }
      }
      for i in first..<added {
        if !held.contains(sk.points[i].id) {
          to_fix.push(i)
        }
      }
      let most = @sketch.max_constraints()
      if sk.constraints.length() + to_fix.length() > most {
        raise Refused(
          "fixing the drawing's points needs more than the sketch's \{most} constraints",
        )
      }
      let batch = sk.batch()
      for p in to_fix {
        batch.fix(p)
      }
    }
    sketch.become(sk)
    (ids, texts, to_fix.length(), group)
  } catch {
    Refused(_) as e => raise e
    e => raise Refused(said(e))
  }
}

///|
/// What the sketch says when it doesn't take something.
pub fn said(e : Error) -> String {
  match e {
    @sketch.Unknown(what) => "unknown sketch entity `\{what}`"
    @sketch.WrongKind(what, why) =>
      "`\{what}` is the wrong kind of entity for this: \{why}"
    @sketch.Duplicate(what) => "duplicate id `\{what}`"
    @sketch.Invalid(why) => "invalid value: \{why}"
    @sketch.TooLarge =>
      "sketch is too large (at most \{@sketch.max_points()} points or curves); simplify the drawing, split it across sketches or raise Preferences > Sketch > Largest sketch (up to \{@sketch.CEILING_POINTS}) — changing scale does not reduce how many curves it has"
    e => e.to_string()
  }
}
