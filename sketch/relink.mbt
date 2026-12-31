// Following a link's source: its curves take the shape that is read now and stay the same curves where
// they can be told, with what is constrained to them. Ported from `crates/sketch/src/link.rs`, and
// `repair_link` of `crates/engine/src/cmd/sketch_links.rs`.

///|
/// What following a link did.
#derive(Eq, Debug)
pub(all) struct LinkUpdate {
  /// Its shape changed, and its curves were made again.
  rebuilt : Bool
  /// The constraints that found nothing to hold on to and went.
  dropped : Array[String]
}

///|
/// The words of a list that a file has for a link.
fn Link::words(self : Link, name : String) -> Array[String] {
  guard self.saved is Object(o) && o.get(name) is Some(Array(l)) else {
    return []
  }
  l.map(x => if x is String(s) { s } else { "" })
}

///|
fn Link::with_fields(self : Link, change : (Map[String, Json]) -> Unit) -> Link {
  guard self.saved is Object(o) else { return self }
  let o = o.copy()
  change(o)
  { ..self, saved: Json::object(o), }
}

///|
/// What the link follows: a face, an edge, a body.
fn Link::follows(self : Link, what : String) -> Bool {
  self.saved is Object({ "source": Object({ "type": String(kind), .. }), .. }) &&
  kind == what
}

///|
/// Whether its curves are a closed outline: a face, but not a section of one.
fn Link::is_closed_outline(self : Link) -> Bool {
  self.follows("face") && self.kind != Intersect
}

///|
/// The same, with none of its lines deleted.
fn Link::is_whole_outline(self : Link) -> Bool {
  self.is_closed_outline() && self.words("omit_edges").is_empty()
}

///|
fn Sketch::change_link(
  self : Sketch,
  id : String,
  change : (Map[String, Json]) -> Unit,
) -> Unit {
  self.links = self.links.map(l => {
    if l.id == id {
      l.with_fields(change)
    } else {
      l
    }
  })
}

///|
fn Sketch::set_link_lost(self : Sketch, id : String, lost : Bool) -> Unit {
  self.change_link(id, o => {
    if lost {
      o["lost"] = Json::boolean(true)
    } else {
      o.remove("lost")
    }
  })
}

///|
/// The curves of a link, in the order they were made.
pub fn Sketch::link_curves(self : Sketch, id : String) -> Array[Int32] {
  Array::makei(self.curves.length(), i => i).filter(i => {
    self.curves[i].link == Some(id)
  })
}

///|
/// The points of a link, in the order they were made.
pub fn Sketch::link_points(self : Sketch, id : String) -> Array[Int32] {
  Array::makei(self.points.length(), i => i).filter(i => {
    self.points[i].link == Some(id)
  })
}

///|
/// A curve as a link would draw it, where its points are now.
pub fn Sketch::curve_link_geom(self : Sketch, curve : Int32) -> LinkGeom? {
  guard self.curves.get(curve) is Some({ kind, .. }) else { return None }
  let p = (i : Int32) => self.points[i].pos
  Some(
    match kind {
      Line(a~, b~) => Line(p(a), p(b))
      Circle(c~, r~) => Circle(p(c), r)
      Arc(c~, a~, b~) => Arc(c=p(c), a=p(a), b=p(b))
      Conic(a~, b~, apex~, rho~) => Conic(a=p(a), apex=p(apex), b=p(b), rho~)
      Ellipse(c~, m~, r~) => Ellipse(c=p(c), major=p(m), minor=r)
      Spline(pts~, control~, degree~, periodic~, nurbs~, ..) =>
        Spline(pts=pts.map(p), control~, degree~, periodic~, nurbs~)
    },
  )
}

///|
/// What a link draws now: its curves, then its points that no curve of it uses.
pub fn Sketch::link_geometry(self : Sketch, id : String) -> Array[LinkGeom] {
  let curves = self.link_curves(id)
  let used = Set([])
  for c in curves {
    for p in self.curves[c].kind.point_ids() {
      used.insert(p)
    }
  }
  [
    ..curves.filter_map(c => self.curve_link_geom(c)),
    ..self
    .link_points(id)
    .filter(p => !used.contains(p))
    .map(p => LinkGeom::Point(self.points[p].pos)),
  ]
}

///|
/// A curve for comparing it with another reading of it.
fn Sketch::placed_curve(self : Sketch, curve : Int32) -> Placed {
  let p = (i : Int32) => self.points[i].pos
  match self.curves[curve].kind {
    Line(a~, b~) => { curve: Line(0, 1), at: [p(a), p(b)], }
    Circle(c~, r~) => { curve: Circle(0, r), at: [p(c)], }
    Arc(c~, a~, b~) => { curve: Arc(0, 1, 2), at: [p(c), p(a), p(b)], }
    Conic(a~, b~, apex~, rho~) =>
      { curve: Conic(0, 1, 2, rho), at: [p(a), p(b), p(apex)], }
    Ellipse(c~, m~, r~) => { curve: Ellipse(0, 1, r), at: [p(c), p(m)], }
    Spline(pts~, control~, degree~, periodic~, nurbs~, ..) => {
      let form = { control, degree, periodic, nurbs, }
      { curve: Spline(0, 0, 0, 0, form), at: pts.map(p), }
    }
  }
}

///|
/// The curves of link `id` that `fresh`, the same sketch with the link read again, has otherwise or no
/// more: how far a frozen link has fallen behind its source. By their ids.
pub fn Sketch::link_curves_differing(
  self : Sketch,
  fresh : Sketch,
  id : String,
) -> Array[String] {
  let out = []
  for c in self.link_curves(id) {
    let name = self.curves[c].id
    let same = fresh.curve_index(name) is Some(now) &&
      same_curve(self.placed_curve(c), fresh.placed_curve(now))
    if !same {
      out.push(name)
    }
  }
  out
}

///|
/// Take what the points of a curve don't say from the one it is now.
fn Sketch::take_values(self : Sketch, curve : Int32, now : LCurve) -> Unit {
  let c = self.curves[curve]
  c.kind = match (c.kind, now) {
    (Circle(c~, ..), Circle(_, r)) => Circle(c~, r~)
    (Ellipse(c~, m~, ..), Ellipse(_, _, r)) => Ellipse(c~, m~, r~)
    (Conic(a~, b~, apex~, ..), Conic(_, _, _, rho)) =>
      Conic(a~, b~, apex~, rho~)
    (Spline(pts~, handles~, ..), Spline(_, _, _, _, form)) =>
      Spline(
        pts~,
        control=form.control,
        degree=form.degree,
        periodic=form.periodic,
        nurbs=form.nurbs,
        handles~,
      )
    (kind, _) => kind
  }
}

///|
/// The link's curves over its own points, where they still are as a link makes them.
fn Sketch::link_as_made(
  self : Sketch,
  curves : Array[Int32],
  points : Array[Int32],
) -> Array[LCurve]? {
  let place = places(points)
  let out = []
  for c in curves {
    let kind = self.curves[c].kind
    let mut own = true
    let at = kind
      .point_ids()
      .map(p => {
        match place.get(p) {
          Some(i) => i
          None => {
            own = false
            -1
          }
        }
      })
    if !own {
      return None
    }
    let made : LCurve = match kind {
      Line(..) => Line(at[0], at[1])
      Circle(r~, ..) => Circle(at[0], r)
      Arc(..) => Arc(at[0], at[1], at[2])
      Conic(a~, b~, apex~, rho~) => Conic(place[a], place[b], place[apex], rho)
      Ellipse(r~, ..) => Ellipse(at[0], at[1], r)
      Spline(control~, degree~, periodic~, nurbs~, handles~, pts~) => {
        let n = pts.length()
        if !handles.is_empty() || n < 2 {
          return None
        }
        let first = if n > 2 { at[1] } else { 0 }
        for k in 1..<(n - 1) {
          if at[k] != first + k - 1 {
            return None
          }
        }
        let form = { control, degree, periodic, nurbs, }
        Spline(at[0], at[n - 1], first, n - 2, form)
      }
    }
    out.push(made)
  }
  Some(out)
}

///|
/// A face's outline by the arcs the sketch holds, where the new reading only cuts the same circle
/// elsewhere.
fn Sketch::saved_circle_partition(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
) -> Array[LinkGeom]? {
  guard self.link(id) is Some(link) &&
    link.kind is Project &&
    link.is_whole_outline() &&
    link.words("curve_edges").is_empty() else {
    return None
  }
  let held = self.link_curves(id).filter_map(c => self.curve_link_geom(c))
  let arcs = (l : Array[LinkGeom]) => {
    l.filter_map(g => if g is Arc(c~, a~, b~) { Some((c, a, b)) } else { None })
  }
  let old = arcs(held)
  let new = arcs(geom)
  if old.length() == held.length() &&
    new.length() == geom.length() &&
    same_closed_arc_circle(old, new) {
    Some(held)
  } else {
    None
  }
}

///|
/// Arcs of a link that together are one whole circle.
priv struct Halves {
  point : Int32
  centre : @values.Vec2
  r : Double
  arcs : Array[(@values.Vec2, @values.Vec2)]
  mut sweep : Double
}

///|
/// `geom` with each whole circle that the sketch holds in arcs given as those arcs: a circular edge was
/// once read as two halves, and what is outside the link names them. `None` where there is none.
fn Sketch::saved_halves(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
) -> Array[LinkGeom]? {
  let groups : Array[Halves] = []
  for ci in self.link_curves(id) {
    guard self.curves[ci].kind is Arc(c=point, ..) &&
      self.curve_link_geom(ci) is Some(Arc(c~, a~, b~)) else {
      continue
    }
    let r = c.dist(a)
    let sweep = rem_euclid((b - c).angle() - (a - c).angle(), @values.TAU)
    match
      groups.search_by(g => {
        g.point == point && (g.r - r).abs() <= SAME_TOL * (1.0 + r)
      }) {
      Some(k) => {
        groups[k].arcs.push((a, b))
        groups[k].sweep += sweep
      }
      None => groups.push({ point, centre: c, r, arcs: [(a, b)], sweep, })
    }
  }
  groups.retain(g => {
    let tol = SAME_TOL * (1.0 + g.r)
    g.arcs.length() >= 2 &&
    (g.sweep - @values.TAU).abs() <= SAME_TOL &&
    g.arcs.all(arc => {
      (g.centre.dist(arc.0) - g.r).abs() <= tol &&
      (g.centre.dist(arc.1) - g.r).abs() <= tol
    })
  })
  if groups.is_empty() {
    return None
  }
  let circles = []
  for i, g in geom {
    if g is Circle(c, r) {
      circles.push((i, c, r))
    }
  }
  let pieces : Map[Int32, Array[LinkGeom]] = Map([])
  for g in groups {
    let tol = SAME_TOL * (1.0 + g.r)
    let free = circles.filter(x => !pieces.contains(x.0))
    let size = (x : (Int32, @values.Vec2, Double)) => (x.2 - g.r).abs()
    let about = free.filter(x => x.1.dist(g.centre) <= tol)
    // Where it was; else about the same centre, nearest in size; else the only one of the same size;
    // else the one circle that an edge is.
    let mut at = -1
    for x in about {
      if at < 0 && size(x) <= tol {
        at = x.0
      }
    }
    if at < 0 {
      let mut least = @double.infinity
      for x in about {
        if size(x) < least {
          least = size(x)
          at = x.0
        }
      }
    }
    if at < 0 && free.filter(x => size(x) <= tol) is [x] {
      at = x.0
    }
    if at < 0 &&
      geom.length() == 1 &&
      groups.length() == 1 &&
      circles is [x, ..] {
      at = x.0
    }
    guard geom.get(at) is Some(Circle(c, r)) else { continue }
    let on = (p : @values.Vec2) => {
      (p - g.centre).normalized().map(d => c + d.scale(r))
    }
    let arcs = g.arcs.filter_map(arc => {
      match (on(arc.0), on(arc.1)) {
        (Some(a), Some(b)) => Some(LinkGeom::Arc(c~, a~, b~))
        _ => None
      }
    })
    if arcs.length() == g.arcs.length() && !pieces.contains(at) {
      pieces[at] = arcs
    }
  }
  if pieces.is_empty() {
    return None
  }
  let out = []
  for i, g in geom {
    match pieces.get(i) {
      Some(arcs) => out.append(arcs)
      None => out.push(g)
    }
  }
  Some(out)
}

///|
/// `geom` with the one arc that the sketch holds in two pieces cut where it is there. `None` where no
/// arc is, or more than one could be.
fn Sketch::saved_arc_split(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
) -> Array[LinkGeom]? {
  let curves = self.link_curves(id)
  if curves.length() != geom.length() + 1 || curves.length() > MAX_FAMILY {
    return None
  }
  let saved = curves.filter_map(c => {
    if self.curve_link_geom(c) is Some(Arc(c~, a~, b~)) {
      Some((c, a, b))
    } else {
      None
    }
  })
  let mut split = None
  for index, edge in geom {
    guard edge is Arc(c~, a~, b~) else { continue }
    let radius = c.dist(a)
    let tol = MERGE_TOL * (1.0 + radius)
    let on_circle = (p : @values.Vec2) => (p.dist(c) - radius).abs() <= tol
    if !(radius.is_finite() && radius > tol && on_circle(b) && a.dist(b) > tol) {
      continue
    }
    let begins = saved.filter(s => {
      s.0.dist(c) <= tol && s.1.dist(a) <= tol && on_circle(s.2)
    })
    let ends = saved.filter(s => {
      s.0.dist(c) <= tol && s.2.dist(b) <= tol && on_circle(s.1)
    })
    guard begins is [(_, _, join)] &&
      ends is [(_, other, _)] &&
      join.dist(other) <= tol else {
      continue
    }
    let from_start = (p : @values.Vec2) => {
      rem_euclid((p - c).angle() - (a - c).angle(), @values.TAU)
    }
    let middle = from_start(join)
    let slack = tol / radius
    guard middle > slack &&
      middle + slack < from_start(b) &&
      (join - c).normalized() is Some(d) else {
      continue
    }
    if split is Some(_) {
      return None
    }
    let join = c + d.scale(radius)
    split = Some(
      (index, LinkGeom::Arc(c~, a~, b=join), LinkGeom::Arc(c~, a=join, b~)),
    )
  }
  guard split is Some((index, first, second)) else { return None }
  Some([..geom[:index], first, second, ..geom[index + 1:]])
}

///|
/// `geom` with each spline that runs along an arc the sketch holds, within a thousandth of its radius,
/// given as that arc. `None` where none does.
fn Sketch::saved_arcs(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
) -> Array[LinkGeom]? {
  let arcs = self
    .link_curves(id)
    .filter_map(c => {
      if self.curve_link_geom(c) is Some(Arc(c~, a~, b~)) {
        Some((c, a, b))
      } else {
        None
      }
    })
  if arcs.is_empty() {
    return None
  }
  let used = Array::make(arcs.length(), false)
  let mut changed = false
  let out = geom.map(g => {
    guard g is Spline(pts~, control~, degree~, periodic=false, nurbs~) else {
      return g
    }
    let along = match nurbs {
      Some(k) => k.polyline(pts, degree)
      None => spline_polyline(pts, control, degree)
    }
    guard along is [p0, .., p1] else { return g }
    for k, arc in arcs {
      let (c, a, b) = arc
      let r = c.dist(a)
      let dev = 1.0e-3 * r
      if used[k] || !(r > 0.0 && r.is_finite()) || (c.dist(b) - r).abs() > dev {
        continue
      }
      let (na, nb) = if p0.dist(a) <= dev && p1.dist(b) <= dev {
        (p0, p1)
      } else if p0.dist(b) <= dev && p1.dist(a) <= dev {
        (p1, p0)
      } else {
        continue
      }
      let start = (a - c).angle()
      let sweep = rem_euclid((b - c).angle() - start, @values.TAU)
      let slack = dev / r
      let on = (p : @values.Vec2) => {
        let turn = rem_euclid((p - c).angle() - start, @values.TAU)
        (c.dist(p) - r).abs() <= dev &&
        (turn <= sweep + slack || turn >= @values.TAU - slack)
      }
      guard along.all(on) && (nb - na).normalized() is Some(d) else { continue }
      // About the point nearest the old centre from which the new ends are as far.
      let mid = na.lerp(nb, 0.5)
      let across = d.perp()
      used[k] = true
      changed = true
      return Arc(c=mid + across.scale((c - mid).dot(across)), a=na, b=nb)
    }
    g
  })
  if changed {
    Some(out)
  } else {
    None
  }
}

///|
/// Put link `id` in the place of what it follows now: `geom`, with the name of the edge that each piece
/// comes from where it has one. Its curves stay the same ones where the shape is the same, or where the
/// names say so; else the link is made again and what the sketch holds on it moves to the curves that
/// match. An outline whose loops can't be told is refused, and the link is marked lost.
pub fn Sketch::update_link(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
  names~ : Array[String] = [],
) -> LinkUpdate raise SketchError {
  self.update_link_from(id, geom, names, picked=false)
}

///|
/// Let link `id` follow what link `other` of `fresh` follows, a sketch on the same plane that was given
/// the new source: its curves stay the same ones where they match, with their constraints; the update
/// says which went. Of an outline that can't be matched none is kept. Follow it with a solve.
pub fn Sketch::relink(
  self : Sketch,
  id : String,
  fresh : Sketch,
  other : String,
) -> LinkUpdate raise SketchError {
  guard self.link(id) is Some(link) else { raise Unknown(id) }
  guard fresh.link(other) is Some({ saved: Object(now), .. } as source) else {
    raise Unknown(other)
  }
  if link.kind is Text {
    raise Invalid("a text is not a reference")
  }
  let geom = fresh.link_geometry(other)
  if geom.is_empty() {
    raise Invalid("the new source gave nothing")
  }
  let names = source.words("curve_edges")
  let before = self.copy()
  errdefer self.become(before)
  self.change_link(id, o => {
    for name in ["lost", "frozen", "omit_edges", "curve_edges"] {
      o.remove(name)
    }
    for
      name in [
        "source", "face_name", "edge_name", "vertex_name", "placement", "sketch_placements",
        "auto_face",
      ] {
      match now.get(name) {
        Some(value) => o[name] = value
        None => o.remove(name)
      }
    }
  })
  self.update_link_from(id, geom, names, picked=true)
}

///|
/// Whether every name is one, and none is there twice.
fn all_named_once(names : Array[String]) -> Bool {
  let seen = Set([])
  !names.is_empty() && names.all(n => n != "" && seen.insert_and_check(n))
}

///|
/// Where each name is, -1 where it is there more than once.
fn name_places(names : Array[String]) -> Map[String, Int32] {
  let out = Map([])
  for i, n in names {
    if n != "" {
      out[n] = if out.contains(n) { -1 } else { i }
    }
  }
  out
}

///|
fn Sketch::update_link_from(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
  names : Array[String],
  picked~ : Bool,
) -> LinkUpdate raise SketchError {
  guard self.link(id) is Some(link) else { raise Unknown(id) }
  let n = geom.length()
  let held = self.link_curves(id).length()
  // A link to one edge has that edge's name, also from before curves had names of their own.
  let edge : Array[String] = if link.kind is Project &&
    link.follows("edge") &&
    n == 1 &&
    held == 1 &&
    link.saved is Object({ "edge_name": String(name), .. }) {
    [name]
  } else {
    []
  }
  let names = if names.is_empty() { edge } else { names }
  let stored = match link.words("curve_edges") {
    [] => edge
    l => l
  }
  let named = names.length() == n && stored.length() == n && held == n && n > 0
  let mut order = None
  let mut lay = None
  if named {
    if all_named_once(stored) && all_named_once(names) {
      let place = name_places(names)
      let l = stored.filter_map(name => place.get(name))
      if l.length() == n {
        order = Some(l)
      }
    } else if self.order_by_partial_names(id, stored, geom, names)
      is Some((l, reordered)) {
      order = Some(l)
      lay = Some(reordered)
    }
  }
  let by_face = if named && order is None && link.kind is Intersect {
    self.pair_by_face(id, stored, geom, names)
  } else {
    None
  }
  let (geom, names) = match order {
    Some(l) => (l.map(j => geom[j]), l.map(j => names[j]))
    None => (geom, names)
  }
  // A name that is there once in each reading is one whole edge, whatever became of the others.
  let identities = match by_face {
    Some(pairs) => pairs
    None => {
      let pairs = []
      if stored.length() == held && names.length() == n {
        let old = name_places(stored)
        let new = name_places(names)
        for i, name in stored {
          if old.get(name) is Some(once) &&
            once == i &&
            new.get(name) is Some(j) &&
            j >= 0 {
            pairs.push((i, j))
          }
        }
      }
      pairs
    }
  }
  let reading : LinkReading = {
    geom,
    in_name_order: order is Some(_),
    identities,
    by_face: by_face is Some(_),
    lay,
    picked,
  }
  let (update, read) = self.update_link_read(id, reading)
  // The names of the edges its curves stand for now, where they are known.
  let edges = match read {
    Some(read) if names.length() == n => read.map(j => names[j])
    _ => []
  }
  let known = !edges.is_empty() &&
    edges.length() == self.link_curves(id).length()
  self.change_link(id, o => {
    if known {
      o["curve_edges"] = Json::array(edges.map(name => Json::string(name)))
    } else {
      o.remove("curve_edges")
    }
  })
  update
}

///|
/// A section's pieces paired by the faces they are on, where names alone don't tell them: a face that
/// has as many pieces as it had keeps them, by their places on it, and the others take the places that
/// are left. `None` where that puts every piece where it was.
fn Sketch::pair_by_face(
  self : Sketch,
  id : String,
  stored : Array[String],
  geom : Array[LinkGeom],
  names : Array[String],
) -> Array[(Int32, Int32)]? {
  let group = (l : Array[String]) => {
    let out : Map[String, Array[Int32]] = Map([])
    for i, n in l {
      if n != "" {
        match out.get(n) {
          Some(there) => there.push(i)
          None => out[n] = [i]
        }
      }
    }
    out
  }
  let spots = geom.map(g => g.spot())
  let was = self
    .link_curves(id)
    .map(c => {
      match self.curve_link_geom(c) {
        Some(g) => g.spot()
        None => @values.vec2(0.0, 0.0)
      }
    })
  let fresh = group(names)
  let pairs = []
  for name, h in group(stored) {
    if fresh.get(name) is Some(f) && f.length() == h.length() {
      let order = pair_by_place(h.map(i => was[i]), f.map(j => spots[j]))
      for k, i in h {
        pairs.push((i, f[order[k]]))
      }
    }
  }
  let moved = pairs.any(pair => {
    let (i, j) = pair
    let own = spots[j].dist(was[i])
    i != j || spots.any(s => s.dist(was[i]) < own - 1.0e-9)
  })
  if !moved {
    return None
  }
  let rest = (taken : (Int32) -> Bool) => {
    Array::makei(geom.length(), i => i).filter(i => !taken(i))
  }
  let old_left = rest(i => pairs.any(pair => pair.0 == i))
  let new_left = rest(j => pairs.any(pair => pair.1 == j))
  for k, i in old_left {
    pairs.push((i, new_left[k]))
  }
  pairs.sort_by((a, b) => a.0.compare(b.0))
  Some(pairs)
}

///|
/// Draw a new link's curves and points. Raises where `geom` has nothing that can be drawn, or too much.
pub fn Sketch::draw_link(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
) -> Unit raise SketchError {
  guard self.link(id) is Some(link) else { raise Unknown(id) }
  self.build_link(id, link_layout(geom, link.kind)) |> ignore
}

///|
/// Keep the names of the edges that a link's curves were just drawn from, one for each of `geom`. A
/// link whose curves aren't `geom` one for one keeps none.
pub fn Sketch::name_link_curves(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
  names : Array[String],
) -> Unit {
  guard self.link(id) is Some(link) else { return }
  let one_for_one = names.length() == geom.length() &&
    self.link_curves(id).length() == geom.length() &&
    (try link_layout(geom, link.kind) catch {
      _ => false
    } noraise {
      lay => lay.curves.length() == geom.length() && lay.lone.is_empty()
    })
  self.change_link(id, o => {
    if one_for_one && !names.is_empty() {
      o["curve_edges"] = Json::array(names.map(name => Json::string(name)))
    } else {
      o.remove("curve_edges")
    }
  })
}

///|
/// Make a link again that can't be told to be what it was, where nothing in the sketch holds on to it,
/// so that nothing is lost. Raises where something may, or for an outline whose loops cross or touch,
/// and the sketch is as it was.
pub fn Sketch::renew_link(
  self : Sketch,
  id : String,
  geom : Array[LinkGeom],
  names~ : Array[String] = [],
) -> LinkUpdate raise SketchError {
  guard self.link(id) is Some(link) else { raise Unknown(id) }
  let points = self.link_points(id)
  let curves = self.link_curves(id)
  let own_points = places(points)
  let own_curves = places(curves)
  let ids = curves.map(c => self.curves[c].id)
  let held = !self.patterns.is_empty() ||
    !self.groups.is_empty() ||
    !self.offsets.is_empty() ||
    !self.freeform_offsets.is_empty() ||
    !self.freeform_chain_offsets.is_empty() ||
    !self.wire_constraints.is_empty() ||
    self.curves.any(c => {
      c.link != Some(id) && c.kind.point_ids().any(p => own_points.contains(p))
    }) ||
    // It would be drawn in the profiles again.
    curves.any(c => self.curves[c].construction) ||
    // A text that runs along one of them.
    self.links.any(other => {
      other.saved
      is Object(
        {
          "source": Object(
            { "style": Object({ "path": String(path), .. }), .. },
          ),
          ..
        },
      ) &&
      ids.contains(path)
    }) ||
    self.constraints.any(k => {
      let (ps, cs) = k.kind.indices()
      ps.any(p => own_points.contains(p)) || cs.any(c => own_curves.contains(c))
    })
  if held {
    raise Invalid(
      "the projection's curves are held by the sketch; last geometry retained",
    )
  }
  let lay = link_layout(geom, link.kind)
  if link.is_whole_outline() &&
    lay.lone.is_empty() &&
    !on_one_line(lay.curves, lay.pts) &&
    boundaries(lay.curves, lay.pts) is None {
    raise Invalid(
      "projected face boundaries cross, touch or have ambiguous topology; last geometry retained",
    )
  }
  self.rebuild_link(id, lay, points, curves, None, [], false, None)
  self.name_link_curves(id, geom, names)
  self.set_link_lost(id, false)
  { rebuilt: true, dropped: [], }
}
