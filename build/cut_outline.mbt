// Where a plane goes through a body: what Intersect draws in a sketch, and what such a sketch
// has to follow. Ported from `body_section` and `exact_face_section` of
// `crates/doc/src/project.rs`; the body is cut by the plane, and the outline is that of the
// faces the cut makes. Lines, circles and arcs; anything else is refused.

///|
/// A piece of the outline, on the plane.
#derive(Eq, Debug)
pub(all) enum CutPiece {
  Straight(@values.Vec2, @values.Vec2)
  /// A whole circle: its middle and radius.
  Ring(@values.Vec2, Double)
  /// Counter-clockwise from the second place to the third, about the first.
  Bow(@values.Vec2, @values.Vec2, @values.Vec2)
}

///|
priv suberror Uncut {
  Uncut(String)
}

///|
/// How far from the plane something may be and still lie on it.
const ON_SKETCH : Double = 1.0e-7

///|
/// The outline of the body, or of its face `face`, where the plane goes through it: each piece
/// with the face it lies on, in the order the original has them as far as is known. Empty where
/// they don't meet; the reason where it can't be told.
pub fn Body::cut_outline(
  self : Body,
  plane : @values.Plane,
  face? : Int32,
) -> Result[Array[(Int32, CutPiece)], String] {
  guard self.shape.brep is Some(brep) else {
    return Err("That body has no faces here.")
  }
  Ok(cut_outline(brep, plane, face)) catch {
    Uncut(why) => Err(why)
  }
}

///|
/// Where edge `edge` of the body goes through the plane, or why that can't be told.
pub fn Body::cut_edge(
  self : Body,
  plane : @values.Plane,
  edge : Int32,
) -> Result[Array[@values.Vec2], String] {
  guard self.shape.brep is Some(brep) && brep.edges.get(edge) is Some(edge) else {
    return Err("That edge is not there.")
  }
  Ok(crossings(brep, edge, plane)) catch {
    Uncut(why) => Err(why)
  }
}

///|
/// An edge on the plane as a piece; `None` for one of no length.
fn cut_piece(
  brep : @brep.Brep,
  edge : @brep.Edge,
  plane : @values.Plane,
) -> CutPiece? raise Uncut {
  let a = plane.to_local(brep.vertices[edge.vertices.0].point)
  let b = plane.to_local(brep.vertices[edge.vertices.1].point)
  match edge.curve {
    Line(..) => if (b - a).len() > 1.0e-7 { Some(Straight(a, b)) } else { None }
    Circle(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      if edge.vertices.0 == edge.vertices.1 {
        return Some(Ring(plane.to_local(frame.origin), radius))
      }
      if (b - a).len() <= 1.0e-7 {
        return None
      }
      // The middle goes where it is as far from both ends.
      let across = (b - a).scale(1.0 / (b - a).len())
      let middle = (a + b).scale(0.5)
      let side = @values.vec2(-across.y, across.x)
      let centre = middle +
        side.scale((plane.to_local(frame.origin) - middle).dot(side))
      Some(
        if axis.dot(plane.normal()) > 0.0 {
          Bow(centre, a, b)
        } else {
          Bow(centre, b, a)
        },
      )
    }
    _ =>
      raise Uncut(
        "Part of that outline is neither straight nor round here. This port can't do that yet.",
      )
  }
}

///|
/// Where an edge goes through the plane.
fn crossings(
  brep : @brep.Brep,
  edge : @brep.Edge,
  plane : @values.Plane,
) -> Array[@values.Vec2] raise Uncut {
  let height = (p : @values.Vec3) => (p - plane.origin).dot(plane.normal())
  let on = p => plane.to_local(p)
  let lies = "That edge lies in this sketch. Project it instead."
  match edge.curve {
    Line(..) => {
      let a = brep.vertices[edge.vertices.0].point
      let b = brep.vertices[edge.vertices.1].point
      let (p, q) = (height(a), height(b))
      if p.abs() <= ON_SKETCH && q.abs() <= ON_SKETCH {
        raise Uncut(lies)
      }
      if (p > ON_SKETCH && q > ON_SKETCH) || (p < -ON_SKETCH && q < -ON_SKETCH) {
        return []
      }
      let t = p / (p - q)
      let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
      [on(a + (b - a).scale(t))]
    }
    Circle(frame~, radius~) => {
      let x = radius * frame.x_axis.dot(plane.normal())
      let y = radius * frame.y_axis.dot(plane.normal())
      let far = (x * x + y * y).sqrt()
      let h = height(frame.origin)
      if far <= ON_SKETCH {
        if h.abs() <= ON_SKETCH {
          raise Uncut(lies)
        }
        return []
      }
      if h.abs() > far + ON_SKETCH {
        return []
      }
      let way = @det.atan2(y, x)
      let c = -h / far
      let off = @det.acos(
        if c > 1.0 {
          1.0
        } else if c < -1.0 {
          -1.0
        } else {
          c
        },
      )
      let (from, to) = edge.interval
      let slack = ON_SKETCH / radius
      let out = []
      for t in [way - off, way + off] {
        // The same turn as the edge's own.
        let turn = TAU
        let t = t + ((from - slack - t) / turn).ceil() * turn
        if t <= to + slack {
          let p = on(
            frame.origin +
            (
              frame.x_axis.scale(radius * @det.cos(t)) +
              frame.y_axis.scale(radius * @det.sin(t))
            ),
          )
          if !out.iter().any(q => (p - q).len() <= ON_SKETCH) {
            out.push(p)
          }
        }
      }
      out
    }
    _ =>
      raise Uncut(
        "Only straight and round edges can be cut by the sketch; this port can't do the others yet.",
      )
  }
}

///|
/// The outline of the body, or of one face, where the plane goes through it: each piece with the
/// face it lies on. The body is cut there, and the outline is that of the faces the cut makes.
fn cut_outline(
  brep : @brep.Brep,
  plane : @values.Plane,
  only : Int32?,
) -> Array[(Int32, CutPiece)] raise Uncut {
  let normal = plane.normal()
  let height = (p : @values.Vec3) => (p - plane.origin).dot(normal)
  let tolerance = fmax(@tess.body_size(brep) * 1.0e-6, 1.0e-8)
  for face in brep.faces {
    let facing = match face.surface {
      Plane(origin~, u_axis~, v_axis~) => Some((origin, u_axis.cross(v_axis)))
      PlaneThrough(origin~, u_point~, v_point~) =>
        Some((origin, (u_point - origin).cross(v_point - origin)))
      _ => None
    }
    if facing is Some((origin, way)) &&
      height(origin).abs() <= tolerance &&
      way.cross(normal).len() <= 1.0e-9 * way.len() {
      raise Uncut(
        "A flat face of that body lies in this sketch. Project it instead; this port can't cut there yet.",
      )
    }
  }
  let mut reach = 0.0
  for e in brep.edges {
    let (from, to) = e.interval
    for k in 0..<=8 {
      let p = curve_point(e, from + (to - from) * (k.to_double() / 8.0))
      reach = fmax(reach, (p - plane.origin).len())
    }
  }
  let reach = 4.0 * (reach + @tess.body_size(brep))
  let corner = (x : Double, y : Double) => @values.vec2(x * reach, y * reach)
  let tool = @extrude.extrude_region(
    plane,
    {
      outer: @values.Loop2::polygon([
        corner(-1.0, -1.0),
        corner(1.0, -1.0),
        corner(1.0, 1.0),
        corner(-1.0, 1.0),
      ]),
      holes: [],
    },
    0.0,
    reach,
  ) catch {
    _ => raise Uncut("This port can't cut that body there yet.")
  }
  // Only measured, it leaves no rim on the body.
  let (made, _) = @boolean.uncertain_rims(() => {
    @boolean.boolean(brep, tool.brep, Intersection)
  }) catch {
    e => raise Uncut("This port can't cut that body there yet: \{e.message()}.")
  }
  guard made.body is Some(part) else { return [] }
  let cap = (f : Int32) => {
    let from = made.origins[f].faces
    !from.is_empty() && from.iter().all(o => o.0 == 1)
  }
  let out : Array[(Int32, CutPiece)] = []
  for f in 0..<part.faces.length() {
    guard cap(f) else { continue }
    for l in part.faces[f].loops {
      guard l is Edges(edges~) else { continue }
      for used in edges {
        let edge = part.edges[used.edge]
        let beside = edge.uses
          .iter()
          .map(u => u.face)
          .find_first(other => other != f && !cap(other))
        guard beside is Some(beside) &&
          made.origins[beside].faces.iter().find_first(o => o.0 == 0)
          is Some((_, from)) else {
          raise Uncut("This port can't tell which face that cut is on.")
        }
        guard only is None || only == Some(from) else { continue }
        let trace = cut_piece(part, edge, plane)
        // Seen from the front the material is on the left; a slanted face, or one asked for
        // alone, runs the other way.
        let upright = only is None && stands(brep.faces[from].surface, normal)
        let trace = match trace {
          Some(Straight(a, b)) =>
            Some(
              if used.forward == upright {
                CutPiece::Straight(b, a)
              } else {
                Straight(a, b)
              },
            )
          other => other
        }
        if trace is Some(trace) {
          out.push((from, trace))
        }
      }
    }
  }
  let first = (p : (Int32, CutPiece)) => {
    only is None && stands(brep.faces[p.0].surface, normal)
  }
  let along = (t : CutPiece) => {
    match t {
      Straight(a, b) => {
        let way = b - a
        a.dot(way) / way.len()
      }
      _ => 0.0
    }
  }
  let out = joined(out)
  out.sort_by((p, q) => {
    match (first(p), first(q)) {
      (true, false) => -1
      (false, true) => 1
      _ =>
        if p.0 == q.0 {
          along(p.1).compare(along(q.1))
        } else {
          p.0.compare(q.0)
        }
    }
  })
  out
}

///|
/// The pieces by their faces, with the arcs of one circle that a seam parted put together.
fn joined(pieces : Array[(Int32, CutPiece)]) -> Array[(Int32, CutPiece)] {
  let pieces = pieces.copy()
  pieces.sort_by_key(p => p.0)
  let near = (p : @values.Vec2, q : @values.Vec2) => (p - q).len() <= 1.0e-6
  let out : Array[(Int32, CutPiece)] = []
  let mut left = pieces
  while !left.is_empty() {
    let (face, first) = left[0]
    let mut trace = first
    let mut rest = left[1:].to_owned()
    while trace is Bow(m, a, b) {
      let next = rest.search_by(p => {
        p.0 == face &&
        p.1 is Bow(n, c, d) &&
        near(m, n) &&
        ((a - m).len() - (c - n).len()).abs() <= 1.0e-6 &&
        (near(b, c) || near(d, a))
      })
      guard next is Some(i) && rest[i].1 is Bow(_, c, d) else { break }
      rest = rest[:i].to_owned() + rest[i + 1:].to_owned()
      trace = if near(b, c) && near(d, a) {
        Ring(m, (a - m).len())
      } else if near(b, c) {
        Bow(m, a, d)
      } else {
        Bow(m, c, b)
      }
    }
    out.push((face, trace))
    left = rest
  }
  out
}

///|
/// Whether a surface is square to the planes along `normal`, or goes round an axis on them.
fn stands(surface : @brep.Surface, normal : @values.Vec3) -> Bool {
  match surface {
    Plane(u_axis~, v_axis~, ..) => {
      let way = u_axis.cross(v_axis)
      way.dot(normal).abs() <= 1.0e-9 * way.len()
    }
    PlaneThrough(origin~, u_point~, v_point~) => {
      let way = (u_point - origin).cross(v_point - origin)
      way.dot(normal).abs() <= 1.0e-9 * way.len()
    }
    Cylinder(frame~, ..) | Cone(frame~, ..) =>
      frame.x_axis.cross(frame.y_axis).dot(normal).abs() <= 1.0e-9
    _ => false
  }
}

///|
/// What a link that intersects a body, a face or an edge with the sketch draws now: the pieces
/// with the names of their faces, and an edge's points. `None` where that can't be told.
fn Run::cut_now(
  self : Run,
  f : Feature,
  link : Map[String, Json],
  plane : @values.Plane,
) -> (Array[(String, CutPiece)], Array[@values.Vec2])? {
  guard link.get("source") is Some(Object(source)) else { return None }
  let of_body = (body : Body, face : Int32?) => {
    match body.cut_outline(plane, face?) {
      Ok(pieces) =>
        Some(
          (
            pieces.map(p => {
              (body.shape.faces.get(p.0).map_or("", n => n.name), p.1)
            }),
            [],
          ),
        )
      Err(_) => None
    }
  }
  match text_in(source, "type") {
    Some("body") => {
      guard text_in(source, "body") is Some(name) &&
        self.bodies.iter().find_first(b => b.name == name) is Some(body) &&
        !body.differs() &&
        (self.seen_from(f, body).is_identity() catch { _ => false }) else {
        return None
      }
      of_body(body, None)
    }
    Some("face") => {
      guard text_in(link, "face_name") is Some(name) &&
        self.faces_named(f, name, text_in(source, "body")) is [hit] &&
        hit.body.shape.brep is Some(brep) &&
        brep.faces.search_by(face => physical_equal(face, hit.face)) is Some(i) else {
        return None
      }
      of_body(hit.body, Some(i))
    }
    Some("edge") => {
      guard text_in(link, "edge_name") is Some(name) else { return None }
      let (body, brep, edge, by) = self.found_edge(
        f,
        name,
        vector_in(source, "at"),
      ) catch {
        _ => return None
      }
      guard by.is_identity() && !body.differs() else { return None }
      Some(([], crossings(brep, edge, plane))) catch {
        _ => None
      }
    }
    _ => None
  }
}

///|
/// Points along a piece.
fn CutPiece::points(self : CutPiece) -> Array[@values.Vec2] {
  let round = (m : @values.Vec2, r : Double, from : Double, sweep : Double) => {
    Array::makei(33, k => {
      let t = from + sweep * (k.to_double() / 32.0)
      m + @values.vec2(r * @det.cos(t), r * @det.sin(t))
    })
  }
  match self {
    Straight(a, b) =>
      Array::makei(33, k => a + (b - a).scale(k.to_double() / 32.0))
    Ring(m, r) => round(m, r, 0.0, TAU)
    Bow(m, a, b) => {
      let from = @det.atan2(a.y - m.y, a.x - m.x)
      let mut sweep = @det.atan2(b.y - m.y, b.x - m.x) - from
      if sweep <= 0.0 {
        sweep += TAU
      }
      round(m, (a - m).len(), from, sweep)
    }
  }
}

///|
/// Where the points of `curve` are when it is the piece, which has to be of the same kind.
fn CutPiece::placed(
  self : CutPiece,
  curve : @sketch.Curve,
  sketch : @sketch.Sketch,
) -> Array[(Int32, @values.Vec2)]? {
  match (curve.kind, self) {
    (Line(a=p, b=q), Straight(a, b)) => {
      guard sketch.points.get(p) is Some(old_p) &&
        sketch.points.get(q) is Some(old_q) else {
        return None
      }
      // The same way round as it was.
      let was = old_q.pos - old_p.pos
      let turn = was.dot(b - a)
      guard turn.abs() > 0.9 * was.len() * (b - a).len() else { return None }
      Some(if turn > 0.0 { [(p, a), (q, b)] } else { [(p, b), (q, a)] })
    }
    (Circle(c~, ..), Ring(m, _)) => Some([(c, m)])
    (Arc(c~, a=p, b=q), Bow(m, a, b)) => Some([(c, m), (p, a), (q, b)])
    _ => None
  }
}

///|
/// Put the points a link that intersects made where its pieces are now. Each curve's piece has
/// the name of its face, and is by far the nearest of those with that name.
fn Run::follow_cut(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  link : Map[String, Json],
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
  guard text_in(link, "id") is Some(id) &&
    !is_on(link, "lost") &&
    field(link, "placement") is None &&
    list_in(link, "omit_edges").is_empty() &&
    list_in(link, "sketch_placements").is_empty() &&
    self.cut_now(f, link, plane) is Some((pieces, spots)) else {
    return None
  }
  let put = (points : Array[(Int32, @values.Vec2)]) => {
    points
    .iter()
    .all(entry => {
      let (i, p) = entry
      match placed.get(i) {
        Some(q) => (p - q).len() <= SAME_POINT
        None => {
          placed[i] = p
          true
        }
      }
    })
  }
  if text_in(link, "edge_name") is Some(_) {
    let own = []
    for i, p in sketch.points {
      if p.link == Some(id) {
        own.push(i)
      }
    }
    guard own is [i] && spots is [p] && put([(i, p)]) else { return None }
    return Some(())
  }
  let curves = sketch.curves.filter(c => c.link == Some(id))
  let names = texts(link.get("curve_edges").unwrap_or(Json::array([]))).unwrap_or([],
  )
  guard !curves.is_empty() && curves.length() == pieces.length() else {
    return None
  }
  let named = names.length() == curves.length()
  // Each curve's piece: the nearest by far, of those with its name if `named`.
  let pairs = (named : Bool) => {
    let out : Array[(Int32, Array[(Int32, @values.Vec2)])] = []
    let taken : Set[Int32] = Set([])
    for k, curve in curves {
      let mut best : (Double, Int32, Array[(Int32, @values.Vec2)])? = None
      let mut next = @double.infinity
      for j, piece in pieces {
        let (name, piece) = piece
        if named && names[k] != name {
          continue
        }
        guard piece.placed(curve, sketch) is Some(points) else { continue }
        let mut far = 0.0
        for entry in points {
          guard sketch.points.get(entry.0) is Some(p) else { return None }
          far = fmax(far, (p.pos - entry.1).len())
        }
        match best {
          Some((d, _, _)) if d <= far => next = fmin(next, far)
          _ => {
            if best is Some((d, _, _)) {
              next = d
            }
            best = Some((far, j, points))
          }
        }
      }
      // Two alike could have changed places.
      guard best is Some((d, j, points)) &&
        (next == @double.infinity || 10.0 * d < next) &&
        !taken.contains(j) else {
        return None
      }
      taken.insert(j)
      out.push((j, points))
    }
    Some(out)
  }
  // Up to version 21 other faces had these names: where each curve was tells.
  let found = if named && self.renamed_in_sheets(names) {
    let lain = pairs(false)
    let own = pairs(true)
    if !(lain is Some(a) && own is Some(b) && a.map(x => x.0) == b.map(x => x.0)) {
      say_of_pick("face", names[0])
    }
    match lain {
      Some(_) => lain
      None => own
    }
  } else {
    pairs(named)
  }
  guard found is Some(found) else { return None }
  for k, curve in curves {
    guard found.get(k) is Some((j, points)) && put(points) else { return None }
    if curve.kind is Circle(c~, ..) && pieces[j].1 is Ring(_, r) {
      curve.kind = Circle(c~, r~)
    }
  }
  Some(())
}
