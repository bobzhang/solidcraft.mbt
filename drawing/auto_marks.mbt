// Ported from crates/doc/src/drawing/auto_marks.rs and the automatic part of
// crates/engine/src/drawing_scene_marks.rs: a view's automatic centre marks, the circles through
// evenly laid holes, and the centre lines of round features seen from the side.

///|
const MAX_MARK_EXCLUSIONS : Int32 = 10000

///|
/// The most circular edges one view's marks are grouped from.
const MAX_MARK_EDGES : Int32 = 2048

///|
const RIM_GAP_RADIANS : Double = 1.0e-6

///|
/// A circular edge that a view sees face-on.
priv struct RoundEdge {
  edge : ModelEdge
  index : Int32
  faces : Array[Int32]
  centre : Vec2
  radius : Double
  /// Its height over the view's plane, which tells the front rim from the back one.
  depth : Double
  start : Double
  sweep : Double
  /// The round hole whose wall it runs round.
  hole : Int32?
}

///|
/// The edges that make one circle.
priv struct Rim {
  centre : Vec2
  radius : Double
  owner : ModelEdge
  sources : Array[ModelEdge]
  faces : Array[Int32]
}

///|
/// A mark on the largest rim of one round feature, and all the edges it stands for.
priv struct MarkSpot {
  centre : Vec2
  radius : Double
  sources : Array[ModelEdge]
}

///|
priv struct AxisSpot {
  ends : (Vec3, Vec3)
  sources : Array[ModelEdge]
}

///|
priv struct BoltCircle {
  mut holes : Array[Int32]
  centre : Vec2
  diameter : Double
}

///|
fn order_of_paths(a : Array[UInt64], b : Array[UInt64]) -> Int32 {
  for i in 0..<imin(a.length(), b.length()) {
    let by = a[i].compare(b[i])
    if by != 0 {
      return by
    }
  }
  a.length().compare(b.length())
}

///|
fn owner_order(a : ModelEdge, b : ModelEdge) -> Int32 {
  let by = by_code_points(a.body, b.body)
  if by != 0 {
    return by
  }
  let by = a.feature.compare(b.feature)
  if by != 0 {
    by
  } else {
    order_of_paths(a.path, b.path)
  }
}

///|
fn source_order(a : ModelEdge, b : ModelEdge) -> Int32 {
  let by = owner_order(a, b)
  if by != 0 {
    by
  } else {
    by_code_points(a.name, b.name)
  }
}

///|
/// Edges in order, each once.
fn ordered_sources(edges : Array[ModelEdge]) -> Array[ModelEdge] {
  edges.sort_by(source_order)
  let out : Array[ModelEdge] = []
  for edge in edges {
    if !(out.last() is Some(last) && source_order(last, edge) == 0) {
      out.push(edge)
    }
  }
  out
}

///|
fn Part::edge(self : Part, name : String) -> ModelEdge {
  { body: self.name, feature: self.feature, name, path: self.path, }
}

///|
/// The circular edges of a body that the view through `basis` sees face-on.
fn Bodies::round_edges(
  self : Bodies,
  part : Part,
  basis : Plane,
) -> Array[RoundEdge] raise DrawingError {
  let named = self.named(part)
  guard part.own.shape.brep is Some(brep) else { return [] }
  let holes : Map[Int32, Int32] = Map([])
  let ends = (i : Int32) => {
    match named.points(i, 2) {
      [a, m, b] => Some((a, m, b))
      [a, b] => Some((a, a.lerp(b, 0.5), b))
      _ => None
    }
  }
  for k, rims in round_holes(brep, ends) {
    for rim in rims {
      holes[rim] = k
    }
  }
  let normal = basis.x.cross(basis.y)
  let tol = fmax(named.size() * 1.0e-7, 1.0e-9) * 10.0
  let out = []
  for i, edge in brep.edges {
    // A free-form curve that is no rational one only comes near a circle.
    guard edge.curve is (Circle(..) | RationalSpline(..)) &&
      named.round(i) is Some(round) &&
      finite(round.radius) &&
      round.radius > 0.0 &&
      named.name(i) != "" else {
      continue
    }
    if edge.curve is RationalSpline(..) &&
      named
      .points(i, SAMPLES)
      .any(p => (p.dist(round.center) - round.radius).abs() > tol) {
      continue
    }
    let axis = part.place.vector(round.axis)
    if round.radius * axis.cross(normal).len() > tol {
      continue
    }
    let from = to_local(basis, part.place.point(round.start))
    let centre = to_local(basis, part.place.point(round.center))
    let depth = (part.place.point(round.start) - basis.origin).dot(normal)
    if !centre.is_finite() || !finite(depth) || !(round.angle > 0.0) {
      continue
    }
    out.push({
      edge: part.edge(named.name(i)),
      index: i,
      faces: faces_of(edge),
      centre,
      radius: round.radius,
      depth,
      start: (from - centre).angle(),
      sweep: if axis.dot(normal) < 0.0 {
        -round.angle
      } else {
        round.angle
      },
      hole: holes.get(i),
    })
  }
  out
}

///|
/// The faces an edge is of, each once, in order.
fn faces_of(edge : @brep.Edge) -> Array[Int32] {
  let out = []
  for use_ in edge.uses {
    if !out.contains(use_.face) {
      out.push(use_.face)
    }
  }
  out.sort()
  out
}

///|
/// The centre lines of a body's round features that the view sees from the side.
fn Bodies::axis_spots(
  self : Bodies,
  part : Part,
  basis : Plane,
) -> Array[AxisSpot] raise DrawingError {
  let named = self.named(part)
  guard part.own.shape.brep is Some(brep) else { return [] }
  side_on_axes(brep, part.vector_back(basis.x.cross(basis.y))).map(axis => {
    ends: (part.place.point(axis.ends.0), part.place.point(axis.ends.1)),
    sources: axis.rims.filter_map(i => {
      match named.name(i) {
        "" => None
        name => Some(part.edge(name))
      }
    }),
  })
}

///|
/// Whether arcs, each by its start and sweep, go all round their circle.
fn full_rim(spans : Array[(Double, Double)]) -> Bool {
  let parts : Array[(Double, Double)] = []
  for span in spans {
    let (start, sweep) = span
    if !finite(start) ||
      !finite(sweep) ||
      sweep == 0.0 ||
      sweep.abs() > TAU + RIM_GAP_RADIANS {
      return false
    }
    let width = fmin(sweep.abs(), TAU)
    let first = rem_euclid(
      rem_euclid(start, TAU) + (if sweep < 0.0 { -width } else { 0.0 }),
      TAU,
    )
    let end = first + width
    parts.push((first, fmin(end, TAU)))
    if end > TAU {
      parts.push((0.0, end - TAU))
    }
  }
  parts.sort()
  guard parts is [(first, last), .. rest] else { return false }
  let mut end = last
  for part in rest {
    if part.0 - end > RIM_GAP_RADIANS {
      return false
    }
    end = fmax(end, part.1)
  }
  first + (TAU - end) <= RIM_GAP_RADIANS
}

///|
fn close_length(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-7 + fmax(a.abs(), b.abs()) * 1.0e-9
}

///|
fn same_centre(a : Vec2, b : Vec2, radius : Double) -> Bool {
  a.dist(b) <= 1.0e-7 + radius * 1.0e-9
}

///|
/// The items in the groups that `joined` ties them into, each group by its first item.
fn[T] tied(items : Array[T], joined : (T, T) -> Bool) -> Array[Array[T]] {
  let parents = Array::makei(items.length(), i => i)
  let root = (i : Int32) => {
    let mut r = i
    while parents[r] != r {
      r = parents[r]
    }
    parents[i] = r
    r
  }
  for i in 0..<items.length() {
    for j in (i + 1)..<items.length() {
      let (a, b) = (root(i), root(j))
      if a != b && joined(items[i], items[j]) {
        if a < b {
          parents[b] = a
        } else {
          parents[a] = b
        }
      }
    }
  }
  let slots : Map[Int32, Array[T]] = Map([])
  let out = []
  for i, item in items {
    let r = root(i)
    match slots.get(r) {
      Some(group) => group.push(item)
      None => {
        let group = [item]
        slots[r] = group
        out.push(group)
      }
    }
  }
  out
}

///|
/// The marks circular edges make. Arcs of one circle that share a face make a rim when they go all
/// round it, or are what a keyway leaves of one hole; rims on one centre that share a face make one
/// mark, as large as the largest.
fn mark_spots(edges : Array[RoundEdge]) -> Array[MarkSpot] {
  edges.sort_by((a, b) => {
    let by = source_order(a.edge, b.edge)
    if by != 0 {
      by
    } else {
      a.index.compare(b.index)
    }
  })
  let share = (a : Array[Int32], b : Array[Int32]) => {
    a.iter().any(f => b.contains(f))
  }
  let rims : Array[Rim] = []
  for
    members in tied(edges, (a, b) => {
      let radius = fmax(a.radius, b.radius)
      owner_order(a.edge, b.edge) == 0 &&
      same_centre(a.centre, b.centre, radius) &&
      close_length(a.radius, b.radius) &&
      (a.depth - b.depth).abs() <= 1.0e-7 + radius * 1.0e-9 &&
      share(a.faces, b.faces)
    }) {
    let holes = members.filter_map(e => e.hole)
    let one_hole = holes is [first, ..] && holes.all(h => h == first)
    if !one_hole && !full_rim(members.map(e => (e.start, e.sweep))) {
      continue
    }
    let faces = []
    for e in members {
      for f in e.faces {
        if !faces.contains(f) {
          faces.push(f)
        }
      }
    }
    rims.push({
      centre: members[0].centre,
      radius: members[0].radius,
      owner: members[0].edge,
      sources: ordered_sources(members.map(e => e.edge)),
      faces,
    })
  }
  let marks = []
  for
    members in tied(rims, (a, b) => {
      owner_order(a.owner, b.owner) == 0 &&
      same_centre(a.centre, b.centre, fmax(a.radius, b.radius)) &&
      share(a.faces, b.faces)
    }) {
    let mut largest = members[0]
    for rim in members {
      let by = rim.radius.compare(largest.radius)
      if by > 0 || (by == 0 && source_order(rim.owner, largest.owner) >= 0) {
        largest = rim
      }
    }
    let sources = []
    for rim in members {
      sources.append(rim.sources)
    }
    marks.push({
      centre: largest.centre,
      radius: largest.radius,
      sources: ordered_sources(sources),
    })
  }
  let order = Array::makei(marks.length(), i => i)
  order.sort_by((i, j) => {
    let (a, b) = (marks[i], marks[j])
    let mut by = source_order(a.sources[0], b.sources[0])
    for
      pair in [
        (a.centre.x, b.centre.x),
        (a.centre.y, b.centre.y),
        (a.radius, b.radius),
      ] {
      if by == 0 {
        by = pair.0.compare(pair.1)
      }
    }
    if by == 0 {
      i.compare(j)
    } else {
      by
    }
  })
  order.map(i => marks[i])
}

///|
/// One hole centre of a body in a view: the marks of holes in line behind each other fold to one.
priv struct HoleSpot {
  at : Vec2
  world : Vec3
  mut radius : Double
  marks : Array[Int32]
}

///|
/// The circles through three to 64 holes laid evenly round them. The holes of each size propose
/// one, and all of a body's holes together; a circle then takes every hole that lies on it.
fn bolt_circles(
  marks : Array[MarkSpot],
  basis : Plane,
) -> Array[BoltCircle] raise DrawingError {
  let normal = basis.x.cross(basis.y)
  let world = (p : Vec2) => {
    basis.origin + basis.x.scale(p.x) + basis.y.scale(p.y)
  }
  // The marks stand by their first source, so each body's follow one another.
  let owners : Array[Array[Int32]] = []
  for i, mark in marks {
    let p = world(mark.centre)
    if !p.is_finite() ||
      p.x.abs() > 1.0e9 ||
      p.y.abs() > 1.0e9 ||
      p.z.abs() > 1.0e9 {
      continue
    }
    match owners.last() {
      Some(of) if owner_order(marks[of[0]].sources[0], mark.sources[0]) == 0 =>
        of.push(i)
      _ => owners.push([i])
    }
  }
  let out : Array[BoltCircle] = []
  for members in owners {
    let mut extent = 0.0
    for i, a in members {
      for j in (i + 1)..<members.length() {
        extent = fmax(extent, marks[a].centre.dist(marks[members[j]].centre))
      }
    }
    let tol = zone_tolerance(2.0 * extent)
    let spots : Array[HoleSpot] = []
    for i in members {
      let mark = marks[i]
      match spots.iter().find_first(s => s.at.dist(mark.centre) <= tol) {
        Some(spot) => {
          spot.radius = fmin(spot.radius, mark.radius)
          spot.marks.push(i)
        }
        None =>
          spots.push({
            at: mark.centre,
            world: world(mark.centre),
            radius: mark.radius,
            marks: [i],
          })
      }
    }
    if spots.length() < 3 {
      continue
    }
    let sized = Array::makei(spots.length(), i => i)
    sized.sort_by((i, j) => {
      let by = spots[i].radius.compare(spots[j].radius)
      if by == 0 {
        i.compare(j)
      } else {
        by
      }
    })
    let classes : Array[Array[HoleSpot]] = []
    for i in sized {
      let spot = spots[i]
      match classes.last() {
        Some(same) if close_length(same[0].radius, spot.radius) =>
          same.push(spot)
        _ => classes.push([spot])
      }
    }
    if classes.length() > 1 {
      classes.push(spots)
    }
    let proposed : Array[(Vec2, Double)] = []
    for same in classes {
      if same.length() < 3 || same.length() > MAX_ON_CIRCLE {
        continue
      }
      guard hole_circle(same.map(s => s.world), normal)
        is (Some((centre, diameter)), _) else {
        continue
      }
      let centre = to_local(basis, centre)
      let radius = diameter / 2.0
      if centre.is_finite() &&
        finite(radius) &&
        radius > 0.0 &&
        !proposed
        .iter()
        .any(p => p.0.dist(centre) <= tol && (p.1 - radius).abs() <= tol) {
        proposed.push((centre, radius))
      }
    }
    for one in proposed {
      let (centre, radius) = one
      let on = spots.filter(s => (s.at.dist(centre) - radius).abs() <= tol)
      if on.length() < 3 || on.length() > MAX_ON_CIRCLE {
        continue
      }
      guard hole_circle(on.map(s => s.world), normal)
        is (Some((at, diameter)), true) else {
        continue
      }
      let centre = to_local(basis, at)
      if !centre.is_finite() || !finite(diameter) || diameter <= 0.0 {
        continue
      }
      let holes = []
      for spot in on {
        holes.append(spot.marks)
      }
      match
        out
        .iter()
        .find_first(c => {
          let tol = zone_tolerance(fmax(c.diameter, diameter))
          c.centre.dist(centre) <= tol && (c.diameter - diameter).abs() <= tol
        }) {
        Some(same) => same.holes = [..same.holes, ..holes]
        None => out.push({ holes, centre, diameter, })
      }
    }
  }
  out
}

///|
/// The edges a view's rule leaves out, as stored.
fn read_exclusions(json : Json) -> Array[ModelEdge] raise DrawingError {
  let fields = fields_of(json, "a view's automatic centre marks", ["exclude"])
  match given(fields, "exclude") {
    Some(json) => {
      let edges = as_list(json, "the centre marks left out")
      require(
        edges.length() <= MAX_MARK_EXCLUSIONS,
        "a view has at most \{MAX_MARK_EXCLUSIONS} centre mark exclusions",
      )
      edges.map(read_model_edge)
    }
    None => []
  }
}

///|
/// The marks and the lines the shown bodies give the view, before any is left out.
fn MarkedView::scan(
  self : MarkedView,
) -> (Array[MarkSpot], Array[AxisSpot]) raise DrawingError {
  let edges = []
  let lines = []
  for part in self.bodies.parts {
    if part.reference {
      continue
    }
    edges.append(self.bodies.round_edges(part, self.view.basis))
    if edges.length() > MAX_MARK_EDGES {
      raise Invalid("more than \{MAX_MARK_EDGES} automatic-mark edges to group")
    }
    lines.append(self.bodies.axis_spots(part, self.view.basis))
  }
  (mark_spots(edges), lines)
}

///|
/// The edges that `exclude` names on the bodies as they are now, by their keys. One that is gone or
/// in pieces leaves nothing out.
fn MarkedView::left_out(
  self : MarkedView,
  exclude : Array[ModelEdge],
) -> Set[String] raise DrawingError {
  let out : Set[String] = Set([])
  let bodies = self.bodies
  for edge in exclude {
    bodies.chosen.clear()
    bodies.doubtful.clear()
    let found = bodies.edges(edge) catch {
      Invalid(_) => continue
      e => raise e
    }
    if !bodies.doubtful.is_empty() {
      raise NotYet("telling which of several edges with like names is left out")
    }
    if found.whole {
      out.insert(found.part.edge(found.named.name(found.pieces[0])).key())
    }
  }
  out
}

///|
/// The automatic marks of a view by its rule, each round the view's middle.
fn MarkedView::automatic(
  self : MarkedView,
  rule : Json,
) -> Array[Array[Item]] raise DrawingError {
  let { view, frame, iso, .. } = self
  let exclude = read_exclusions(rule)
  let (marks, lines) = self.scan()
  let left_out = self.left_out(exclude)
  let dropped = (sources : Array[ModelEdge]) => {
    sources.any(edge => left_out.contains(edge.key()))
  }
  let over = CENTRE_MARK_OVERSHOOT_MM
  let on_paper = (p : Vec2) => {
    frame.to_paper(
      view.basis.origin + view.basis.x.scale(p.x) + view.basis.y.scale(p.y),
    )
  }
  let scale = view.scale.factor()
  let out = []
  let gone = marks.map(mark => dropped(mark.sources))
  for i, mark in marks {
    if !gone[i] {
      let radius = mark.radius * scale
      out.push(
        centre_cross(on_paper(mark.centre), (radius, radius), [
          over, over, over, over,
        ]).map(seg => centre_stroke(seg, view.line_group, iso)),
      )
    }
  }
  // A circle stays while one of its holes keeps its mark.
  for circle in bolt_circles(marks, view.basis) {
    if circle.holes.all(i => gone[i]) {
      continue
    }
    let radius = circle.diameter / 2.0 * scale
    let centre = on_paper(circle.centre)
    out.push(
      [0.0, PI].map(start => {
        centre_stroke(
          Arc(center=centre, radius~, start~, sweep=PI),
          view.line_group,
          iso,
        )
      }),
    )
  }
  for line in lines {
    if !dropped(line.sources) {
      out.push([
        centre_stroke(
          centre_line(
            frame.to_paper(line.ends.0),
            frame.to_paper(line.ends.1),
            (over, over),
          ),
          view.line_group,
          iso,
        ),
      ])
    }
  }
  out
}
