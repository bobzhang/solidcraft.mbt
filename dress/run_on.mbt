// New in this port, not ported: rounds of edges that end between two earlier rounds which are not
// blended again with them, because something else changed the body since (`later_corners` of
// crates/kernel-solidcore/src/blend_corner.rs gives none then) and no edge past the end is
// picked. SolidCraft's app has the round's cylinder run on through two rounds of ridges at the
// end of a ridge, and of valleys at the end of a valley, and has it stop square to the edge
// where the two are of the other kind (found by asking it). So a prism of the round's section
// is taken off the body, or added to it.

///|
/// How a round's prism ends.
priv enum RunEnd {
  /// Past the body, or at a flat face square to the edge.
  Open
  /// On through two earlier rounds.
  On
  /// Square to the edge at this vertex.
  Square(Int32)
  /// Along the crease that starts at this vertex.
  Along(Int32, Int32)
}

///|
/// The section of a valley's round, a little into the body on both sides.
fn Slice::filling(self : Slice) -> Outline raise DressError {
  let gap = 0.1 * fmin(self.back.0, self.back.1)
  let open = 1.0 + self.normals.0.dot(self.normals.1)
  guard open > 1.0e-3 else { raise too_large() }
  let a = self.into.0.scale(self.back.0)
  let b = self.into.1.scale(self.back.1)
  {
    center: Some(self.center),
    corners: [
      (a, Round_),
      (b, Air),
      (b - self.normals.1.scale(gap), Air),
      (-(self.normals.0 + self.normals.1).scale(gap / open), Air),
      (a - self.normals.0.scale(gap), Air),
    ],
  }
}

///|
/// How the round of the strip ends at the vertex `v`, and how far on along the edge the earlier
/// rounds there reach.
fn Draft::run_end(
  self : Draft,
  s : Strip,
  v : Int32,
  here : Array[(Int32, Int32, Int32)],
  on_record : Array[Int32],
  chained : Bool,
) -> (RunEnd, Double) raise DressError {
  let others : Array[Int32] = []
  for c in here {
    if c.0 != s.faces.0 && c.0 != s.faces.1 && !others.contains(c.0) {
      others.push(c.0)
    }
  }
  match others {
    [f] => {
      guard here.length() == 3 && at(self.faces, f).surface is Plane(..) else {
        raise NotCovered(FOUR_FACES)
      }
      let (_, n) = self.flat_face(f)
      guard !s.concave || n.cross(s.d).len() < 1.0e-9 else {
        raise NotCovered(FOUR_FACES)
      }
      (Open, 0.0)
    }
    [f, g] => {
      guard here.length() == 4 &&
        !(on_record.contains(f) && on_record.contains(g)) else {
        raise NotCovered(FOUR_FACES)
      }
      let (a, x) = self.earlier(f)
      let (b, y) = self.earlier(g)
      let square = (f : Int32) => {
        self.faces[f].surface is Cylinder(frame~, ..) &&
        frame.x_axis.cross(frame.y_axis).dot(s.d).abs() < 1.0e-9
      }
      guard x == y && square(f) && square(g) else {
        raise NotCovered(FOUR_FACES)
      }
      if chained {
        let mut crease : Int32? = None
        for i, e in self.edges {
          if (e.ends.0 == v || e.ends.1 == v) &&
            self.edge_faces(i) is (a, b) &&
            ((a, b) == (f, g) || (a, b) == (g, f)) {
            guard crease is None else { raise NotCovered(FOUR_FACES) }
            crease = Some(i)
          }
        }
        guard crease is Some(crease) else { raise NotCovered(FOUR_FACES) }
        (Along(v, crease), 0.0)
      } else if x == !s.concave {
        (On, fmax(a.radius, b.radius))
      } else {
        (Square(v), 0.0)
      }
    }
    _ => raise NotCovered(FOUR_FACES)
  }
}

///|
/// The body with each round's prism taken off or added.
fn blend_running_on(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  on_record : Array[Int32],
  chained : Bool,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  let corners = draft.corners()
  let (lo, hi) = bounds(draft)
  let size = (hi - lo).len()
  let strips : Array[Strip] = []
  let ends : Array[Int32] = []
  for c in cuts {
    guard c.2 is Round(_) && at(draft.edges, c.1).curve is Line(..) else {
      raise NotCovered(FOUR_FACES)
    }
    let s = strip_of(draft, c.0, c.1, c.2, None)
    guard s.arc is None && s.bent is None && !draft.runs_past_side(s) else {
      raise NotCovered(FOUR_FACES)
    }
    let e = at(draft.edges, c.1).ends
    for v in [e.0, e.1] {
      // rounds that meet each other are another matter
      guard !ends.contains(v) else { raise NotCovered(FOUR_FACES) }
      ends.push(v)
    }
    strips.push(s)
  }
  for s in strips {
    guard draft.keeps_some(s.faces.0, strips) &&
      draft.keeps_some(s.faces.1, strips) else {
      raise NotCovered(FOUR_FACES)
    }
  }
  let (whole, _) = draft.measure()
  let mut volume = whole
  let mut solid = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  for s in strips {
    let outline = if s.concave {
      slice_of(s).filling()
    } else {
      slice_of(s).outline(s.cut)
    }
    let prism : Prism = {
      pick: s.pick,
      edge: s.edge,
      start: s.start,
      d: s.d,
      outline,
      bounds: [],
      ends: [],
      capped: false,
    }
    let v = at(draft.edges, s.edge).ends
    let v = if s.reversed { (v.1, v.0) } else { v }
    let first = draft.run_end(s, v.0, at(corners, v.0), on_record, chained)
    let last = draft.run_end(s, v.1, at(corners, v.1), on_record, chained)
    // where it runs on the original refuses a short edge: it was found to build all that are twice
    // the rounds' radius long, and to fail from somewhere between once and twice on
    guard s.length >= 2.0 * fmax(first.1, last.1) - 1.0e-7 else {
      raise NotCovered(FOUR_FACES)
    }
    let past = (e : (RunEnd, Double)) => {
      match e.0 {
        Open => if s.concave { 0.0 } else { size }
        On => if s.concave { e.1 } else { size }
        Square(_) | Along(_, _) => 0.0
      }
    }
    let low = -past(first)
    let high = s.length + past(last)
    let (tool, kinds) = prism.body(low, high)
    // which of the tool's faces close it, and where
    let caps : Array[RunEnd?] = Array::make(kinds.length(), None)
    for i, f in tool.faces {
      if f.surface is Plane(origin~, u_axis~, v_axis~) &&
        u_axis.cross(v_axis).cross(s.d).len() < 1.0e-9 {
        let t = (origin - s.start).dot(s.d)
        caps[i] = Some(
          if (t - low).abs() < (t - high).abs() {
            first.0
          } else {
            last.0
          },
        )
      }
    }
    // what it changes: one piece, of the body as it was and as it is
    let (piece, _) = if s.concave {
      combined(tool, body, Difference)
    } else {
      combined(body, tool, Intersection)
    }
    guard @boolean.material_regions(piece).length() == 1 &&
      piece.shells.length() == 1 else {
      raise NotCovered(FOUR_FACES)
    }
    let (gone, _) = Draft::of(piece).measure()
    let (next, from) = combined(
      solid,
      tool,
      if s.concave {
        Union
      } else {
        Difference
      },
    )
    let names : Array[FaceFrom] = []
    let mut rounds = 0
    for o in from {
      match o {
        [(0, i), ..] => names.push(at(faces, i))
        [(1, i), ..] =>
          match (at(kinds, i), at(caps, i)) {
            (Round_, _) => {
              names.push(Blend(edge=s.edge, pick=s.pick))
              rounds += 1
            }
            (_, Some(Square(v) | Along(v, _))) => names.push(Corner(v))
            _ => raise NotCovered(FOUR_FACES)
          }
        _ => raise NotCovered(FOUR_FACES)
      }
    }
    guard rounds == 1 else { raise NotCovered(FOUR_FACES) }
    solid = next
    faces = names
    volume += if s.concave { gone } else { -gone }
    for end in [first.0, last.0] {
      guard end is Along(v, crease) && s.cut is Round(size) else { continue }
      let (before, _) = Draft::reading(solid).measure()
      let made = round_crease(
        solid,
        faces,
        v,
        at(draft.vertices, v).point,
        crease,
        s.pick,
        size,
        !s.concave,
      )
      solid = made.body
      faces = made.faces
      let (after, _) = Draft::reading(solid).measure()
      volume += after - before
    }
  }
  let after = Draft::of(solid)
  let (v, _) = after.measure()
  // (each took or gave what it does on the body as it was, so none reaches another)
  guard (v - volume).abs() <= 1.0e-9 * whole else {
    raise NotCovered(FOUR_FACES)
  }
  after.check_joined()
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces, warning, }
}
