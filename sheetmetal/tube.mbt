// A sheet of one rolled face: a tube, a cone, or a part of one. Ported from `Shape` and `face_chart` of
// crates/doc/src/sheet_surface_convert.rs and `Flatten` of
// crates/feature-sheet-metal/src/flat/chart.rs.

///|
/// How far off a helix an edge may run and still be laid out as one: `HELIX_TOL`.
const HELIX_TOL : Double = 1.0e-2

///|
/// An edge as a face's outline runs along it: the edge and its curves in the face's chart, run as
/// its panel's outline does.
priv struct Along {
  edge : Int32
  segs : Array[@values.Seg2]
}

///|
/// How much longer than on the sheet's surface an arc of the panel is laid flat.
fn Panel::stretch(self : Panel) -> Double {
  match self.wound {
    Some(w) => w.stretch
    None => 1.0
  }
}

///|
/// Refuses work on a rolled sheet.
fn Sheet::refuse_wound(self : Sheet) -> Unit raise SheetError {
  if self.panels.any(p => p.wound is Some(_)) {
    raise NotCovered("sheet metal work on a sheet that is one roll")
  }
}

///|
/// The two directions square to a roll's axis its angle is measured from.
fn round_axes(axis : @values.Vec3) -> (@values.Vec3, @values.Vec3) {
  let pick = if axis.x.abs() < 0.9 {
    v3(1.0, 0.0, 0.0)
  } else {
    v3(0.0, 1.0, 0.0)
  }
  let e1 = (pick - axis.scale(pick.dot(axis)))
    .normalized()
    .unwrap_or(v3(1.0, 0.0, 0.0))
  (e1, axis.cross(e1))
}

///|
/// A point of a cylindrical face in its chart: along the axis, and the angle round it, its
/// material on the side `u x v` points to.
fn Barrel::params(self : Barrel, p : @values.Vec3) -> @values.Vec2 {
  let (e1, e2) = round_axes(self.axis)
  let w = p - self.origin
  let turn = @det.atan2(w.dot(e2), w.dot(e1))
  v2(w.dot(self.axis), if self.inward { turn } else { -turn })
}

///|
/// One of a rolled face's outlines as its edges run: each edge and its points in the face's chart,
/// the angle unwrapped.
fn unrolled(
  b : @brep.Brep,
  edges : Array[@brep.OrientedEdge],
  params : (@values.Vec3) -> @values.Vec2,
  sag : Double,
) -> Array[(Int32, Array[@values.Vec2])] raise SheetError {
  let mut angle : Double? = None
  let out = []
  for u in edges {
    let read = rim_points(at(b.edges, u.edge), sag)
    let read = if u.forward { read } else { read.rev() }
    let chart = []
    for p in read {
      let c = params(p.1)
      let y = match angle {
        Some(a) => c.y + ((a - c.y) / TAU).round() * TAU
        None => c.y
      }
      chart.push(v2(c.x, y))
      angle = Some(y)
    }
    if !chart.is_empty() {
      out.push((u.edge, chart))
    }
  }
  out
}

///|
/// Whether an outline ends where it starts, and does not go round the axis.
fn comes_back(
  uses : Array[(Int32, Array[@values.Vec2])],
  tol : Double,
) -> Bool raise SheetError {
  guard uses.get(0) is Some((_, [a, ..])) && uses.last() is Some((_, [.., z])) else {
    return false
  }
  if (a.y - z.y).abs() > 6.0 {
    raise NotCovered("a face that closes round its axis without a seam")
  }
  (a.x - z.x).abs() <= tol * 10.0 && (a.y - z.y).abs() <= 1.0e-6
}

///|
/// Whether the side a rolled face's outline runs round counter-clockwise is the one away from its
/// axis: `params` lays the face out as seen from the axis. None where that can't be told.
fn away_by_turn(
  b : @brep.Brep,
  f : Int32,
  params : (@values.Vec3) -> @values.Vec2,
) -> Bool? raise SheetError {
  let size = size_of_body(b)
  let mut most = 0.0
  for l in at(b.faces, f).loops {
    guard l is Edges(edges~) else { continue }
    let uses = unrolled(b, edges, params, fmax(size * 1.0e-4, 1.0e-4))
    let whole = comes_back(uses, fmax(size * 1.0e-6, 1.0e-6)) catch {
      _ => false
    }
    if !whole {
      return None
    }
    let points = uses.map(u => u.1).flatten()
    let area = @values.Loop2::polygon(points).signed_area()
    if area.abs() > most.abs() {
      most = area
    }
  }
  if most == 0.0 {
    None
  } else {
    Some(most < 0.0)
  }
}

///|
/// A rolled face's outline in its own chart: along a cylinder's axis or a cone's rulings, and the
/// angle round. None where the original can't read it.
fn Skins::chart_of(
  self : Skins,
  f : Int32,
) -> @values.Region2? raise SheetError {
  let read = () => {
    match at(self.skins, f) {
      Plain(x) => Some(x.region)
      Round(x) => Some(self.wound_chart(f, p => x.params(p), radius=x.radius).0)
      Taper(x) => Some(self.wound_chart(f, p => x.params(p)).0)
      _ => None
    }
  }
  read() catch {
    Refused(_) => None
    why => raise why
  }
}

///|
/// A rolled face laid out by `params`: an edge along a ruling or round the axis is straight, any
/// other a cubic spline through its points. `radius`: a cylinder's.
fn Skins::wound_chart(
  self : Skins,
  f : Int32,
  params : (@values.Vec3) -> @values.Vec2,
  radius? : Double,
) -> (@values.Region2, Array[Along]) raise SheetError {
  let sag = fmax(size_of_body(self.body) * 1.0e-4, 1.0e-4)
  let loops : Array[
    (Array[(Int32, Array[@values.Seg2])], Double, Double, @values.Vec2?),
  ] = []
  for l in at(self.body.faces, f).loops {
    guard l is Edges(edges~) else { continue }
    let read = unrolled(self.body, edges, params, sag)
    if read.is_empty() {
      continue
    }
    if !comes_back(read, self.tol) {
      raise Refused("an outline of the face does not close round it")
    }
    let uses : Array[(Int32, Array[@values.Seg2])] = []
    for u in read {
      let free = match at(self.pairs, u.0) {
        Some((x, y)) => {
          let other = if x == f { y } else { x }
          other != f && self.is_free(other)
        }
        None => false
      }
      let segs = if free &&
        radius is Some(r) &&
        off_helix(u.1, r) is Some(d) &&
        d <= HELIX_TOL {
        [@values.Seg2::Line(a=at(u.1, 0), b=at(u.1, u.1.length() - 1))]
      } else {
        let ends = at(u.1, 0).dist2(at(u.1, u.1.length() - 1))
        if ends <= 1.0e-9 && u.1.length() > 3 {
          spline_through(u.1)
        } else {
          curve_through(u.1)
        }
      }
      uses.push((u.0, segs))
    }
    let segs = uses.map(u => u.1).flatten()
    let mean = segs.fold(init=0.0, (s, g) => s + g.start().y) /
      Int32::max(segs.length(), 1).to_double()
    let seam = read.any(u => read.filter(v => v.0 == u.0).length() == 2)
    let cut = read.length() != 4 || (radius is None && !seam)
    loops.push(
      (
        uses,
        ({ segs, } : @values.Loop2).signed_area(),
        mean,
        if cut {
          read.get(2).map(u => at(u.1, 0))
        } else {
          None
        },
      ),
    )
  }
  stable_sort(loops, (x, y) => y.1.abs().compare(x.1.abs()))
  guard loops.get(0) is Some((_, _, turn, third)) else {
    raise Refused("a face of the body has no edges")
  }
  // The outline a cut left starts past the rim it kept, as SolidCraft's does.
  let start = match third {
    Some(p) => -(p.y / TAU).round() * TAU
    None => 0.0
  }
  let turn = turn + start
  let along = []
  let drawn : Array[@values.Loop2] = []
  for i, l in loops {
    let shift = if i == 0 { start } else { ((turn - l.2) / TAU).round() * TAU }
    let back = (l.1 < 0.0) == (i == 0)
    let uses = l.0.map(u => {
      let segs = if shift == 0.0 {
        u.1
      } else {
        u.1.map(s => moved_seg(s, v2(0.0, shift)))
      }
      (u.0, if back { segs.rev().map(s => s.turned_back()) } else { segs })
    })
    let uses = if back { uses.rev() } else { uses }
    for u in uses {
      along.push({ edge: u.0, segs: u.1, })
    }
    drawn.push({ segs: uses.map(u => u.1).flatten(), })
  }
  ({ outer: at(drawn, 0), holes: drawn[1:].to_owned(), }, along)
}

///|
/// Whether a face is none of the surfaces with a name.
fn Skins::is_free(self : Skins, f : Int32) -> Bool raise SheetError {
  match at(self.body.faces, f).surface {
    Plane(..)
    | PlaneThrough(..)
    | Cylinder(..)
    | Cone(..)
    | Sphere(..)
    | Torus(..) => false
    _ => true
  }
}

///|
/// How far, on a cylinder, points along it and round it lie off the straight way from the first
/// to the last: `off_unrolled_chord`.
fn off_helix(points : Array[@values.Vec2], radius : Double) -> Double? {
  guard points.get(0) is Some(a) && points.last() is Some(b) else {
    return None
  }
  let (dx, dy) = (b.x - a.x, (b.y - a.y) * radius)
  let len = @det.hypot(dx, dy)
  if points.length() < 2 || !(len.is_finite() && len > 0.0) {
    return None
  }
  Some(
    points.fold(init=0.0, (m, p) => {
      fmax(m, ((p.x - a.x) * dy - (p.y - a.y) * radius * dx).abs() / len)
    }),
  )
}

///|
fn moved_seg(s : @values.Seg2, by : @values.Vec2) -> @values.Seg2 {
  carried_seg(@geom.rigid2_identity.then_shift(by), s)
}

///|
/// A curve with its second coordinate `by` times as large; an arc has none here.
fn stretched_seg(s : @values.Seg2, by : Double) -> @values.Seg2 {
  let m = (p : @values.Vec2) => v2(p.x, p.y * by)
  match s {
    Line(a~, b~) => Line(a=m(a), b=m(b))
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=m(p0), p1=m(p1), p2=m(p2), p3=m(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=m(a), apex=m(apex), b=m(b), w~)
    Bezier(ps) => Bezier(ps.map(m))
    Arc(..) => s
  }
}

///|
/// How a panel on a cylinder is wound, where its chart lies, and where its flat does.
priv struct Drum {
  wound : Wound
  place : @geom.Rigid3
  flat_place : @geom.Rigid3
}

///|
/// Panel `index` on the cylinder `c`, from one angle to another and `length` along it. `axes`: the
/// two directions the angle is measured from. Its chart is the length along the axis and the angle
/// times the radius it is laid flat at.
fn Drum::of(
  rule : Rule,
  c : Barrel,
  axes : (@values.Vec3, @values.Vec3),
  index : Int32,
  angles : (Double, Double),
  length : Double,
  other : Double?,
) -> Drum {
  let t = rule.thickness
  let (lo, hi) = angles
  let neutral = if c.inward {
    c.radius - (1.0 - ROLL_K) * t
  } else {
    c.radius + ROLL_K * t
  }
  let (e1, e2) = axes
  let (sin, cos) = @det.sin_cos(if c.inward { lo } else { -lo })
  let out = e1.scale(cos) + e2.scale(sin)
  let z = if c.inward { -out } else { out }
  let y = z.cross(c.axis)
  let anchor : Anchor = {
    panel: index,
    origin: v2(0.0, lo * neutral),
    dir: v2(-1.0, 0.0),
  }
  let bend : Bend = {
    angle: hi - lo,
    radius: if c.inward {
      c.radius - t
    } else {
      c.radius
    },
    toward: c.inward,
    datum: AtTangents,
    length,
    near: (0.0, length),
    far: (0.0, length),
    relief: (Bare, Bare),
    k_factor: Some(ROLL_K),
    roll: None,
    keeps: [],
  }
  {
    wound: {
      form: Drum({ a: anchor, b: anchor, kind: Bent(bend), }, bend),
      stretch: neutral / c.radius,
      other,
    },
    place: {
      x: c.axis,
      y,
      z,
      shift: c.origin + out.scale(c.radius) - y.scale(lo * neutral),
    },
    flat_place: { x: e1, y: e2, z: c.axis, shift: c.origin, },
  }
}

///|
/// A rolled face as a panel of a sheet.
priv struct RolledPanel {
  panel : Panel
  place : @geom.Rigid3
  /// Where the panel's flat lies.
  flat_place : @geom.Rigid3
  /// Each edge of its outline as the panel is laid flat, its material on the left.
  laid : Array[(Int32, Array[@values.Seg2])]
  /// The same in the face's own chart.
  chart : Array[(Int32, Array[@values.Seg2])]
  surface : Charted
  /// The names of its walls.
  known : Array[(Part, String)]
}

///|
/// The face `f` as panel `index` of a sheet. `name_of` gives the names of the body's faces.
fn Skins::rolled_panel(
  self : Skins,
  rule : Rule,
  f : Int32,
  index : Int32,
  name_of : (Int32) -> String raise SheetError,
  feature : String,
) -> RolledPanel raise SheetError {
  let t = rule.thickness
  let name = name_of(f)
  let refuse = (why : String) => {
    Refused(
      "the face `\{name}` at \{spot(self.point_of(f))} can't be a panel: \{why}. Skip it (`\{name}`) to leave it out",
    )
  }
  let (chart, along) = match at(self.skins, f) {
    Round(c) => self.wound_chart(f, p => c.params(p), radius=c.radius)
    Taper(c) => self.wound_chart(f, p => c.params(p))
    _ => raise Broken("a face that is no roll")
  }
  // SolidCraft drops such a hole from the sheet it makes.
  for l in at(self.body.faces, f).loops {
    if l is Edges(edges=[u]) &&
      chart.holes.any(h => {
        along.any(x => x.edge == u.edge && x.segs.length() == h.segs.length())
      }) {
      raise NotCovered("a rolled panel with a round hole in it")
    }
  }
  let (lo, hi) = box_of_segs(chart.outer.segs)
  let angle = hi.y - lo.y
  guard angle > 0.0 && angle <= TAU + 1.0e-6 else {
    raise NotCovered("a rolled face that winds round its axis more than once")
  }
  // A whole tube slit along one line starts at the slit; any other outline at a corner.
  let other = (turn : Double) => {
    if angle < TAU - 1.0e-6 || chart.outer.segs.length() != 4 {
      Some(if lo.y + hi.y > 0.0 { -turn } else { turn })
    } else {
      None
    }
  }
  // What the panel is wound on, how its outline is laid flat, and where its flat lies.
  let (wound, flat, place, flat_place, surface) = match at(self.skins, f) {
    Round(c) => {
      let neutral = if c.inward {
        c.radius - (1.0 - ROLL_K) * t
      } else {
        c.radius + ROLL_K * t
      }
      if !(neutral > 0.0) || (c.inward && !(c.radius - t > 0.0)) {
        raise refuse("a roll's radius must be more than the sheet's thickness")
      }
      let drum = Drum::of(
        rule,
        c,
        round_axes(c.axis),
        index,
        (lo.y, hi.y),
        hi.x - lo.x,
        other(TAU * neutral),
      )
      let flat : (@values.Seg2) -> Array[@values.Seg2] raise SheetError = s => {
        [stretched_seg(s, neutral)]
      }
      let surface : Charted = {
        round: _ => c.radius * c.radius,
        lay: p => v2(p.x, p.y * neutral),
      }
      (drum.wound, flat, drum.place, drum.flat_place, surface)
    }
    Taper(c) => {
      let funnel = Funnel::of(rule, c, lo.y, angle)
      if !(lo.x > 1.0e-6 && lo.x + funnel.shift > 1.0e-6) {
        raise refuse(
          "the cone's neutral surface would pass its apex inside the panel",
        )
      }
      if !(funnel.circle(lo.x + funnel.shift, t).r > 0.0) {
        raise NotCovered("a cone rolled tighter than the sheet is thick")
      }
      let wound : Wound = {
        form: Cone(funnel),
        stretch: 1.0,
        other: other(360.0 * funnel.sin),
      }
      let flat = (s : @values.Seg2) => funnel.laid(s)
      let surface : Charted = {
        round: p => {
          let r = p.x * funnel.sin
          r * r
        },
        lay: p => funnel.flat(p),
      }
      (wound, flat, funnel.place, funnel.place, surface)
    }
    _ => raise Broken("a face that is no roll")
  }
  let laid = []
  for u in along {
    let segs = []
    for s in u.segs {
      segs.append(flat(s))
    }
    laid.push(segs)
  }
  let whole = (l : @values.Loop2) => {
    let segs = []
    for s in l.segs {
      segs.append(flat(s))
    }
    ({ segs, } : @values.Loop2)
  }
  let holes = []
  for h in chart.holes {
    holes.push(whole(h))
  }
  let region : @values.Region2 = { outer: whole(chart.outer), holes, }
  // The names of the walls along the body's edges.
  let beyond = along.map(u => {
    match self.pairs.get(u.edge) {
      Some(Some((x, y))) => Some(if x == f { y } else { x })
      _ => None
    }
  })
  let drawn = []
  let known : Array[(Part, String)] = [(Face(index, true), name)]
  for i, g in beyond {
    guard g is Some(g) &&
      g != f &&
      beyond.filter(o => o == Some(g)).length() == 1 else {
      continue
    }
    let other = name_of(g)
    let edge = if before(name, other) {
      name + "|" + other
    } else {
      other + "|" + name
    }
    let role = "side(\{edge})"
    for s in at(laid, i) {
      drawn.push((s, role))
    }
    known.push((Edge(index, role), feature + ":" + role))
  }
  {
    panel: {
      name: (feature + ":", ":" + name),
      region,
      made: Taken(drawn),
      placed: true,
      wound: Some(wound),
    },
    place,
    flat_place,
    laid: along.mapi((i, u) => (u.edge, at(laid, i))),
    chart: along.map(u => (u.edge, u.segs)),
    surface,
    known,
  }
}

///|
/// The rips along a rolled panel's own seams, the first side's material on the left of each.
fn RolledPanel::seams(
  self : RolledPanel,
  index : Int32,
  gap : Double,
) -> Array[Joint] raise SheetError {
  let joints : Array[Joint] = []
  for i, u in self.laid {
    for k in (i + 1)..<self.laid.length() {
      if self.laid[k].0 != u.0 {
        continue
      }
      guard (u.1, self.laid[k].1) is ([Line(a~, b~)], [Line(a=q, b=p)]) else {
        raise NotCovered("a roll that closes along a seam that is no ruling")
      }
      guard (b - a).unit2() is Some(da) && (q - p).unit2() is Some(db) else {
        raise Broken("an edge with no length")
      }
      joints.push({
        a: { panel: index, origin: a, dir: da, },
        b: { panel: index, origin: p, dir: db, },
        kind: Ripped({
          a: (a, b),
          b: (p, q),
          turn: 0.0,
          lap: Mitre(gap),
          role: None,
          bowed: None,
        }),
      })
    }
  }
  joints
}

///|
/// Refuses a cone that closes along a seam and is more than a plain ring, or is converted leaning
/// every way: SolidCraft doesn't find the seam on its outline there.
fn Skins::refuse_cone_seam(
  self : Skins,
  roll : RolledPanel,
  name : String,
  recognizing : Bool,
) -> Unit raise SheetError {
  guard roll.panel.wound is Some({ form: Cone(_), .. }) else { return }
  let twice = (e : Int32) => roll.laid.filter(u => u.0 == e).length() == 2
  guard roll.laid.iter().find_first(u => twice(u.0)) is Some((e, _)) else {
    return
  }
  let way = roll.place.z
  let leans = way.x.abs() > 1.0e-9 &&
    way.y.abs() > 1.0e-9 &&
    way.z.abs() > 1.0e-9
  let ring = roll.panel.region.holes.is_empty() &&
    roll.laid.length() == 4 &&
    roll.laid.all(u => twice(u.0) || u.1.all(s => s is Arc(..)))
  if !ring || (leans && !recognizing) {
    raise Refused(
      "the edge at \{spot(at(self.rims, e).point(0.5))} on `\{name}` can't be cut open: a rip's edge is not on its panel's outline. To convert the body, pick it as a bend, or skip one of the faces beside it",
    )
  }
}

///|
/// The sheet of the one rolled face `f`, cut open along its own seam where it closes.
fn Skins::tube(
  self : Skins,
  rule : Rule,
  f : Int32,
  name_of : (Int32) -> String raise SheetError,
  feature : String,
  recognizing~ : Bool,
) -> Sheet raise SheetError {
  let roll = self.rolled_panel(rule, f, 0, name_of, feature)
  self.refuse_cone_seam(roll, name_of(f), recognizing)
  {
    rule,
    place: roll.place,
    panels: [roll.panel],
    joints: roll.seams(0, rule.gap),
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid: 0,
    laid_by_size: true,
    flat_place: Some(roll.flat_place),
    roots: [],
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known: roll.known,
  }
}

///|
fn box_of_segs(segs : Array[@values.Seg2]) -> (@values.Vec2, @values.Vec2) {
  let corners = []
  for s in segs {
    let (a, b) = seg_box(s)
    corners.append([a, b])
  }
  box_of(corners)
}

///|
/// The way out of the material at the point `p` of a panel's face.
fn Skins::out_at(
  self : Skins,
  f : Int32,
  p : @values.Vec3,
) -> @values.Vec3 raise SheetError {
  match at(self.skins, f) {
    Plain(x) => -x.place.z
    Round(c) => {
      let w = p - c.origin
      let out = unit_of(w - c.axis.scale(w.dot(c.axis)))
      if c.inward {
        out
      } else {
        -out
      }
    }
    Taper(c) => c.out(p)
    _ => raise Broken("a face that is no panel")
  }
}
