// Rounds and chamfers of straight edges that run into walls standing square on one of the two
// faces beside them, such as the outer edge of a window: the blend goes on to the walls' planes
// and is cut off there, however many walls it meets. After the result version
// `blend-into-square-wall-runs` of the original (crates/kernel/src/result_versions) and its tests
// in crates/engine/src/tests/window_round_saved.rs; written for this port, not ported from its
// round_into_wall.rs.

///|
/// The body with each blend taken off up to the walls around one of its faces. For "a blend larger
/// than the faces beside its edges" and "a blend that ends where other than three faces meet",
/// where the other ways raise them.
fn blend_to_walls(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  let (whole, _) = draft.measure()
  let mut volume = whole
  let mut solid = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  let ends : Array[Int32] = []
  for c in cuts {
    guard at(draft.edges, c.1).curve is Line(..) else { raise too_large() }
    // two that share a corner meet in a mitre past the walls there
    let (v, w) = at(draft.edges, c.1).ends
    guard !ends.contains(v) && !ends.contains(w) else { raise too_large() }
    ends.push(v)
    ends.push(w)
    let s = strip_of(draft, c.0, c.1, c.2, None)
    guard !s.concave else { raise too_large() }
    let floor = match (draft.walled(s, true), draft.walled(s, false)) {
      (true, false) => s.faces.0
      (false, true) => s.faces.1
      _ => raise too_large()
    }
    let (tool, kinds, gone) = draft.tool_to_walls(body, s, floor)
    // where a chamfer runs past the end of the first wall, SolidCraft 0.70.0 cuts another corner
    let walls = kinds.iter().filter(k => k is Wall(_)).count()
    guard c.2 is Round(_) || walls <= 2 else { raise too_large() }
    let (next, from) = combined(solid, tool, Difference)
    let names : Array[FaceFrom] = []
    let mut rounds = 0
    for o in from {
      match o {
        [(0, i), ..] => names.push(at(faces, i))
        [(1, i), ..] =>
          match at(kinds, i) {
            Round_ => {
              names.push(Blend(edge=s.edge, pick=s.pick))
              rounds += 1
            }
            Wall(f) => names.push(Operand(f))
            _ => raise too_large()
          }
        _ => raise too_large()
      }
    }
    guard rounds == 1 else { raise too_large() }
    solid = next
    faces = names
    volume -= gone
  }
  let after = Draft::of(solid)
  let (v, _) = after.measure()
  // (each takes what it does off the body as it was, so none reaches another)
  guard (v - volume).abs() <= 1.0e-9 * whole else { raise too_large() }
  after.check_joined()
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces, warning, }
}

///|
/// Whether every edge of one of the strip's faces that its band reaches, but the strip's own, is
/// the foot of a wall square to that face, and the band ends inside the face.
fn Draft::walled(
  self : Draft,
  s : Strip,
  first : Bool,
) -> Bool raise DressError {
  let (face, into, back) = if first {
    (s.faces.0, s.into.0, s.back.0)
  } else {
    (s.faces.1, s.into.1, s.back.1)
  }
  guard at(self.faces, face).loops is [ring] else { return false }
  let (_, n) = self.flat_face(face)
  let depth = (v : Int32) => (self.vertices[v].point - s.start).dot(into)
  let mut deepest = 0.0
  for q in ring {
    let e = at(self.edges, q.edge)
    guard e.curve is Line(..) else { return false }
    let (x, y) = (depth(e.ends.0), depth(e.ends.1))
    deepest = fmax(deepest, fmax(x, y))
    if q.edge == s.edge || fmin(x, y) > back - 1.0e-7 {
      continue
    }
    // the outline doesn't go behind the edge
    guard fmin(x, y) > -1.0e-7 && self.convex(q.edge) == Some(false) else {
      return false
    }
    let (f, g) = self.edge_faces(q.edge)
    let wall = if f == face { g } else { f }
    guard at(self.faces, wall).surface is Plane(..) &&
      self.flat_face(wall).1.dot(n).abs() < 1.0e-9 else {
      return false
    }
  }
  deepest > back + 1.0e-6
}

///|
/// The prism of a blend between the walls around `floor`, what each of its faces is, and the
/// volume it takes off the body.
fn Draft::tool_to_walls(
  self : Draft,
  body : @brep.Brep,
  s : Strip,
  floor : Int32,
) -> (@brep.Brep, Array[ToolFace], Double) raise DressError {
  let (plane, region) = self.flat_outline(floor)
  let gap = 0.1 * s.reach()
  let (_, n) = self.flat_face(floor)
  let ring = at(self.faces, floor).loops[0]
  // the face's column, wider than it before the edge, where the section goes a little past
  let up = 2.0 * s.reach() + gap
  let column = @extrude.extrude_region(plane, region, -up, gap) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the walls of a blend: \{m}")
  }
  let mut lo = 0.0
  let mut hi = 0.0
  for q in ring {
    let t = (at(self.vertices, q.start(self)).point - s.start).dot(s.d)
    lo = fmin(lo, t)
    hi = fmax(hi, t)
  }
  let prism : Prism = {
    pick: s.pick,
    edge: s.edge,
    start: s.start,
    d: s.d,
    outline: slice_of(s).outline(s.cut),
    bounds: [],
    ends: [],
    capped: false,
  }
  let (long, long_kinds) = prism.body(lo - gap, hi + gap)
  let (tool, from) = combined(long, column.brep, Intersection)
  let kinds : Array[ToolFace] = []
  let bounds = [s.faces.0, s.faces.1]
  for i, o in from {
    match place_of(o, f => f.0 == 0) {
      Some(k) => kinds.push(at(long_kinds, o[k].1))
      None => {
        // in the plane of one of the walls, or of the face across the edge
        guard at(tool.faces, i).surface is Plane(origin~, u_axis~, v_axis~) else {
          raise too_large()
        }
        let m = u_axis.cross(v_axis)
        let mut wall : ToolFace? = None
        for q in ring {
          let e = at(self.edges, q.edge)
          let off = (v : Int32) => {
            (self.vertices[v].point - origin).dot(m).abs()
          }
          if m.dot(n).abs() < 1.0e-9 &&
            off(e.ends.0) < 1.0e-7 &&
            off(e.ends.1) < 1.0e-7 {
            if q.edge == s.edge {
              // the faces beside a square edge: nothing of the body is past it
              guard s.normals.0.dot(s.normals.1).abs() < 1.0e-9 else {
                raise too_large()
              }
              wall = Some(Air)
            } else {
              let (f, g) = self.edge_faces(q.edge)
              let f = if f == floor { g } else { f }
              wall = Some(Wall(f))
              bounds.push(f)
            }
          }
        }
        guard wall is Some(w) else { raise too_large() }
        kinds.push(w)
      }
    }
  }
  // it takes one piece, bounded by those faces alone
  let (inside, from) = combined(body, tool, Intersection)
  guard @boolean.material_regions(inside).length() == 1 &&
    inside.shells.length() == 1 else {
    raise too_large()
  }
  for o in from {
    for f in o {
      guard f.0 == 1 || bounds.contains(f.1) else { raise too_large() }
    }
  }
  let (gone, _) = Draft::reading(inside).measure()
  (tool, kinds, gone)
}
