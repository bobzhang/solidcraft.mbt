// Fillet and Chamfer as features: `blend_raw` and `chamfer_with` of crates/doc/src/eval.rs and
// the size checks of crates/kernel-solidcore/src/checks.rs, over this port's own blends.

///|
/// `v` as one of the kernel's sizes, or its refusal.
fn blend_size(
  v : Double,
  what : String,
  positive : String,
) -> Unit raise DressError {
  guard v.is_finite() && v > 0.0 else { raise Refused(positive) }
  guard v > 1.0e-6 && v < 1.0e6 else {
    raise Refused("\{what} must be between 0.000001 mm and 1000000 mm")
  }
}

///|
/// How a round's size is given and what its section is (`FilletStyle` of
/// crates/doc/src/document.rs; its other styles aren't covered).
#derive(Eq, @debug.Debug)
pub(all) enum FilletStyle {
  /// A circle of the given radius.
  Constant
  /// A circle whose contacts are the given size apart.
  Chord
  /// Curvature-continuous with both faces, between the contacts a circle of the given radius
  /// has.
  Curvature
}

///|
/// The radius of the circle whose contacts with an edge's two faces are `chord` apart, where
/// that is one all along the edge: between flat faces, and round an axis.
fn Draft::chord_radius(
  self : Draft,
  edge : Int32,
  chord : Double,
) -> Double raise DressError {
  let e = at(self.edges, edge)
  let (f, g) = self.edge_faces(edge)
  let known = (i : Int32) => {
    match at(self.faces, i).surface {
      Plane(..) => true
      Cylinder(..) => e.curve is Circle(..)
      _ => false
    }
  }
  guard e.curve is (Line(..) | Circle(..)) && known(f) && known(g) else {
    raise NotCovered("a round by its chord beside a curved face")
  }
  let n = self.normal_of(f, edge)
  let m = self.normal_of(g, edge)
  let half = 0.5 * @det.atan2(n.cross(m).len(), n.dot(m))
  guard half > 1.0e-3 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  0.5 * chord / @det.sin(half)
}

///|
/// The body with the picked edges rounded at one radius. Covered: straight edges between flat
/// faces, ridges and valleys, any number of them, ending at flat faces, in mitres of two and
/// in balls of three; and the circular rims in `rim.mbt`. `rounds` are the body's faces that
/// constant-radius rounds made, where nothing else was done to it since
/// (`Dressed::rounds_on_record`): only then is a corner where they meet blended anew with a round
/// that reaches it (crates/kernel-solidcore/src/blend_corner.rs). Without them it is not covered.
pub fn fillet(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
  keep_edges~ : Bool = false,
  style~ : FilletStyle = Constant,
  rounds~ : Array[Int32] = [],
) -> Dressed raise DressError {
  let blend = (b, face_names, rounds) => {
    fillet_as_it_is(
      b,
      picks,
      radius,
      face_names~,
      allow_nearest~,
      tangent_chain~,
      keep_edges~,
      style~,
      rounds~,
    )
  }
  blend(body, face_names, rounds) catch {
    NotCovered(_) as e =>
      blend_whole_rims(
        body,
        picks,
        face_names,
        allow_nearest,
        tangent_chain,
        e,
        (b, names, now) => blend(b, names, rounds.filter_map(now)),
      )
    e => raise e
  }
}

///|
/// `fillet` of the edges in the pieces that the record has.
fn fillet_as_it_is(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
  keep_edges~ : Bool = false,
  style~ : FilletStyle = Constant,
  rounds~ : Array[Int32] = [],
) -> Dressed raise DressError {
  match style {
    Constant =>
      blend_size(
        radius, "fillet: the size", "fillet: the size must be positive and finite",
      )
    Chord =>
      blend_size(
        radius, "the chord length", "the chord length must be positive",
      )
    Curvature =>
      blend_size(
        radius, "G2 fillet size", "G2 fillet size must be positive and finite",
      )
  }
  let draft = Draft::hollow(body)
  let (picked, warning) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let apart = () => {
    round_apart(body, picked, rounds, warning, (b, picked, rounds) => {
      round_chain(b, picked, radius, keep_edges, rounds, tangent_chain)
    })
  }
  let edges = if tangent_chain {
    chain_of(draft, picked, past_creases=style == Constant) catch {
      NotCovered(why) as e if why == CURVED_CHAIN && style == Constant =>
        return blend_rolling(body, picked, radius, warning, true) catch {
          _ => apart() catch { _ => raise e }
        }
      e => raise e
    }
  } else {
    picked
  }
  if style != Constant {
    let cuts : Array[(Int32, Int32, Cut)] = []
    for e in edges {
      let r = if style == Chord {
        draft.chord_radius(e.1, radius)
      } else {
        radius
      }
      cuts.push((e.0, e.1, Round(r)))
    }
    guard style == Chord ||
      !edges
      .iter()
      .any(e => {
        !is_rim(draft, e.1) && (is_ring(draft, e.1) || is_canal(draft, e.1))
      }) else {
      raise NotCovered("a smooth round along a curved edge")
    }
    // the original doesn't look for what such a round may swallow
    return if cuts.iter().any(c => is_rim(draft, c.1) || is_ring(draft, c.1)) {
      blend_all(
        body,
        cuts,
        warning,
        false,
        styled=true,
        curvature=style == Curvature,
      )
    } else if style == Curvature {
      let edges = (b, c) => blend_edges(b, c, warning, curvature=true)
      let blend = (b, c) => {
        edges(b, c) catch {
          e if e.is_too_large() || e.is_a_short_arc() =>
            blend_seam_away(b, c, warning, edges, ends_first=true) catch {
              _ => raise e
            }
          e => raise e
        }
      }
      let made = blend_or_past(
        body,
        cuts,
        "G2 fillet",
        blend,
        [(true, blend)],
        around=(b, c) => {
          blend_these(b, c, warning, false, styled=true, curvature=true)
        },
      )
      rings_apart(body, cuts, made)
    } else {
      let blend = (b, c) => blend_edges(b, c, warning)
      blend_or_past(body, cuts, "chord fillet", blend, [(true, blend)], around=(
        b,
        c,
      ) => blend_these(b, c, warning, false, styled=true))
    }
  }
  if round_removing(body, draft, picks.points, edges, radius, warning)
    is Some(made) {
    return made
  }
  let cuts : Array[(Int32, Int32, Cut)] = edges.map(e => {
    (e.0, e.1, Round(radius))
  })
  let ends = draft.touch_ends(cuts) catch {
    Refused(why) => raise Refused(why)
    _ => []
  }
  let made = blend_all(
    body,
    cuts,
    warning,
    keep_edges,
    rounds~,
    chained=tangent_chain,
  ) catch {
    // of picks found again elsewhere the original may leave one out
    Refused(why) if warning != "" &&
      why.contains("one blend runs inside the band") => raise too_large()
    // (a chain along one flat face too, whose walls run on into each other)
    NotCovered(why) as e if why == BETWEEN_CURVED ||
      edges.iter().any(e => draft.between_walls(e.1)) =>
      blend_rolling(body, edges, radius, warning, tangent_chain) catch {
        _ => apart() catch { _ => raise e }
      }
    NotCovered(_) as e =>
      apart() catch {
        _ if e.is_at_corners() => {
          let halves = blend_by_halves(body, cuts, warning, 3, (b, c) => {
            blend_all(b, c, "", keep_edges, chained=tangent_chain)
          }) catch {
            _ => raise e
          }
          guard halves is Some(made) else { raise e }
          made
        }
        _ => raise e
      }
    e => raise e
  }
  walls_parted(made, ends, radius) catch {
    _ => made
  }
}

///|
/// The faces that constant-radius rounds made, after a `fillet` of that style on a body whose own
/// were `before` (`Body::rounds` of crates/kernel-solidcore/src/body.rs). Any other step on the
/// body, a chamfer or a hole as much as a move, leaves none.
pub fn Dressed::rounds_on_record(
  self : Dressed,
  before : Array[Int32],
) -> Array[Int32] {
  let out : Array[Int32] = []
  for i, f in self.faces {
    if f is (Blend(..) | Corner(_)) || (f is Operand(j) && before.contains(j)) {
      out.push(i)
    }
  }
  out
}

///|
const INSIDE_OUT : String = "the rounds are too large for the body: they would turn it inside out"

///|
/// The blends of edges that share no vertex one group after another, each on the body as it
/// then is: a group that alone is too large may run past a face at its end.
fn blend_apart(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let left = cuts.copy()
  let groups : Array[Array[(Int32, Int32, Cut)]] = []
  while !left.is_empty() {
    let group = [left.remove(0)]
    let mut grown = true
    while grown {
      grown = false
      for i, c in left {
        let e = at(draft.edges, c.1).ends
        let mut on = false
        for g in group {
          let o = at(draft.edges, g.1).ends
          on = on ||
            e.0 == o.0 ||
            e.0 == o.1 ||
            e.1 == o.0 ||
            e.1 == o.1 ||
            draft.meet_over_an_edge(c, g)
        }
        if on {
          group.push(left.remove(i))
          grown = true
          break
        }
      }
    }
    groups.push(group)
  }
  let alone = cuts.length() == 1
  let strips : Array[Strip] = []
  for c in cuts {
    strips.push(strip_of(draft, c.0, c.1, c.2, None))
  }
  guard draft.ends_fit(strips) else { raise too_large() }
  draft.check_shared_edges(cuts)
  let (whole, _) = draft.measure()
  // what is left where each group is taken off the body as it was
  let mut apart = whole
  if groups.length() > 1 {
    for group in groups {
      let sole = blend_group(body, group, warning, keep_edges && alone)
      let (v, _) = Draft::reading(sole.body).measure()
      apart -= whole - v
    }
    // Of two rounds that each run past both their faces the original makes a body of what neither
    // leaves, less what both do: it refuses one of no volume, and returns others, which are no
    // solids.
    if groups is [[a], [b]] && a.2 is Round(_) && b.2 is Round(_) {
      let s = strip_of(draft, a.0, a.1, a.2, None)
      let o = strip_of(draft, b.0, b.1, b.2, None)
      let past = (s : Strip) => {
        !draft.keeps_some(s.faces.0, [s]) && !draft.keeps_some(s.faces.1, [s])
      }
      if past(s) &&
        past(o) &&
        ![o.faces.0, o.faces.1].contains(s.faces.0) &&
        ![o.faces.0, o.faces.1].contains(s.faces.1) {
        raise if apart >= 0.0 { Refused(INSIDE_OUT) } else { too_large() }
      }
    }
  }
  let mut done : Dressed = {
    body,
    faces: Array::makei(body.faces.length(), i => Operand(i)),
    warning,
  }
  for group in groups {
    let now = Draft::hollow(done.body)
    let here : Array[(Int32, Int32, Cut)] = []
    for c in group {
      let middle = at(draft.edges, c.1).middle()
      let mut found : Int32? = None
      for i, e in now.edges {
        if e.curve is Line(..) && e.distance(middle) < 1.0e-9 {
          guard found is None else { raise too_large() }
          found = Some(i)
        }
      }
      guard found is Some(edge) else { raise too_large() }
      here.push((c.0, edge, c.2))
    }
    let next = blend_group(done.body, here, warning, keep_edges && alone)
    let faces : Array[FaceFrom] = []
    for f in next.faces {
      faces.push(
        match f {
          Operand(i) => at(done.faces, i)
          Blend(edge~, pick~) => {
            guard place_of(here, h => h.1 == edge) is Some(k) else {
              raise Broken("a blend without its edge")
            }
            Blend(edge=at(group, k).1, pick~)
          }
          Corner(v) => {
            // the vertex of the body as it was
            let p = at(now.vertices, v).point
            let mut near = 0
            for i, q in draft.vertices {
              if (q.point - p).len() <
                (at(draft.vertices, near).point - p).len() {
                near = i
              }
            }
            Corner(near)
          }
          f => f
        },
      )
    }
    done = { body: next.body, faces, warning, }
  }
  if groups.length() > 1 {
    let (left, _) = Draft::reading(done.body).measure()
    if (left - apart).abs() > 1.0e-9 * whole {
      // two of them take the same off
      raise too_large()
    }
  }
  done
}

///|
/// Whether two chamfers, not of parallel edges, leave nothing of an edge between their ends.
fn Draft::meet_over_an_edge(
  self : Draft,
  a : (Int32, Int32, Cut),
  b : (Int32, Int32, Cut),
) -> Bool raise DressError {
  // rounds that do are refused by the original
  guard a.2 is Flat(_, _) && b.2 is Flat(_, _) else { return false }
  // of two without a face in common the original refuses what uses the edge up
  let (f, g) = self.edge_faces(a.1)
  let (h, i) = self.edge_faces(b.1)
  guard f == h || f == i || g == h || g == i else { return false }
  let v = at(self.edges, a.1).ends
  let w = at(self.edges, b.1).ends
  for e in self.edges {
    let (p, q) = e.ends
    if (p == v.0 || p == v.1 || q == v.0 || q == v.1) &&
      (p == w.0 || p == w.1 || q == w.0 || q == w.1) &&
      e.curve is Line(..) {
      let long = (at(self.vertices, p).point - at(self.vertices, q).point).len()
      let s = strip_of(self, a.0, a.1, a.2, None)
      let o = strip_of(self, b.0, b.1, b.2, None)
      return s.d.cross(o.d).len() > 1.0e-6 &&
        s.reach() + o.reach() > long + 1.0e-7
    }
  }
  false
}

///|
/// The blends of one group of edges that share vertices, by the first way that covers them.
fn blend_group(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
) -> Dressed raise DressError {
  blend_edges(body, cuts, warning) catch {
    e if e.is_too_large() || e.is_a_corner() || e.is_hidden() || e is Refused(_) =>
      // beside another blend the original rolls past, whatever is asked
      blend_swallowing(body, cuts, warning, keep_edges) catch {
        _ =>
          blend_swallowing(body, cuts, warning, keep_edges, past=true) catch {
            why =>
              chamfer_between_valleys(body, cuts, warning) catch {
                _ =>
                  chamfer_on_a_profile(body, cuts, warning) catch {
                    _ => raise why
                  }
              }
          }
      }
    e => raise e
  }
}

///|
/// The blends by the kind of their edges, or, where straight and curved ones or two curved ones
/// meet round a flat face, all that go round it together.
fn blend_these(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  styled~ : Bool = false,
  curvature~ : Bool = false,
) -> Dressed raise DressError {
  blend_as_recorded(body, cuts, warning, keep_edges, styled~, curvature~) catch {
    // (the wedge of a chain of chamfers isn't read at a flat wall that is recorded as a free one)
    NotCovered(_) as e if !styled &&
      (cuts.length() == 1 || cuts.iter().all(c => c.2 is Round(_))) => {
      guard with_walls_flat(body, cuts) is Some(body) else { raise e }
      // (beside a free wall the original measures a chamfer on the straight section: the same only
      // where the other face is straight across the edge too)
      guard !chamfers_a_bend(body, cuts) else { raise e }
      blend_as_recorded(body, cuts, warning, keep_edges, curvature~) catch {
        _ => raise e
      }
    }
    e => raise e
  }
}

///|
/// Whether a chamfer of `cuts` is beside a face that may bend across the edge.
fn chamfers_a_bend(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  let draft = Draft::of(body)
  for c in cuts {
    guard c.2 is Flat(_, _) else { continue }
    let (a, b) = draft.edge_faces(c.1)
    for f in [a, b] {
      match at(draft.faces, f).surface {
        Sphere(..) | Torus(..) => return true
        Cylinder(..) =>
          if at(draft.edges, c.1).curve is Line(..) {
            return true
          }
        _ => ()
      }
    }
  }
  false
}

///|
/// The same with every face as it is recorded.
fn blend_as_recorded(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  styled~ : Bool = false,
  curvature~ : Bool = false,
) -> Dressed raise DressError {
  blend_by_kind(body, cuts, warning, keep_edges, styled~, curvature~) catch {
    NotCovered(_) as e if !styled && cuts.length() > 1 => {
      let body = with_lines_drawn(body, cuts)
      let draft = Draft::hollow(body)
      // the edges that follow each other from a curved one on, and the others
      let round = cuts.map(c => draft.flat_beside(c.1) is Some(_))
      guard round.contains(true) else { raise e }
      for _ in cuts {
        for i, c in cuts {
          let (a, b) = at(draft.edges, c.1).ends
          for j, o in cuts {
            let (v, w) = at(draft.edges, o.1).ends
            if at(round, j) && (a == v || a == w || b == v || b == w) {
              round[i] = true
            }
          }
        }
      }
      let straight = []
      let curved = []
      for i, c in cuts {
        if at(round, i) {
          curved.push(c)
        } else {
          straight.push(c)
        }
      }
      try {
        let done : Dressed = if straight.is_empty() {
          {
            body,
            faces: Array::makei(body.faces.length(), i => Operand(i)),
            warning,
          }
        } else {
          blend_by_kind(body, straight, warning, keep_edges)
        }
        blend_runs(done, draft, cuts, canal_runs(draft, curved))
      } catch {
        _ => raise e
      }
    }
    e => raise e
  }
}

///|
/// Blends the straight edges together, then the rims one at a time, each found again on the
/// body as it then is.
fn blend_by_kind(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  styled~ : Bool = false,
  curvature~ : Bool = false,
) -> Dressed raise DressError {
  let body = with_lines_drawn(body, cuts)
  if !styled && !curvature {
    let draft = Draft::hollow(body)
    let sectors : Array[Int32] = []
    for c in cuts {
      if draft.is_sector(c, cuts) {
        sectors.push(c.1)
      }
    }
    if !sectors.is_empty() {
      // where that is no way, as any others
      return blend_each_kind(body, cuts, warning, keep_edges, sectors) catch {
        _ => blend_each_kind(body, cuts, warning, keep_edges, [])
      }
    }
  }
  blend_each_kind(body, cuts, warning, keep_edges, [], styled~, curvature~)
}

///|
/// `sectors`: the edges of `cuts` that are arcs of partly turned bodies, blended by sector.mbt.
fn blend_each_kind(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  sectors : Array[Int32],
  styled~ : Bool = false,
  curvature~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let straight : Array[(Int32, Int32, Cut)] = []
  let rims : Array[(Int32, Int32, Cut)] = []
  let curved : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    if sectors.contains(c.1) ||
      is_rim(draft, c.1) ||
      is_ring(draft, c.1) ||
      (!styled && is_meridian(draft, c.1)) {
      rims.push(c)
    } else if is_canal(draft, c.1) {
      curved.push(c)
    } else {
      straight.push(c)
    }
  }
  with_what_runs_on(draft, curved, straight)
  let mut done : Dressed = {
    body,
    faces: Array::makei(body.faces.length(), i => Operand(i)),
    warning,
  }
  if straight.length() > 1 {
    draft.no_ties(straight)
  }
  if !straight.is_empty() {
    done = blend_edges(body, straight, warning, curvature~) catch {
      e if e.is_too_large() && !styled =>
        // nothing may be left of a face
        blend_swallowing(body, straight, warning, keep_edges) catch {
          _ =>
            blend_consuming(body, straight, warning) catch {
              _ =>
                blend_apart(body, straight, warning, keep_edges) catch {
                  Refused(why) => raise Refused(why)
                  _ => {
                    guard !curvature else { raise e }
                    blend_held(body, straight, warning) catch {
                      _ => raise e
                    }
                  }
                }
            }
        }
      Refused(why) if !styled && why.contains("one blend runs inside the band") =>
        blend_apart(body, straight, warning, keep_edges) catch {
          _ => raise Refused(why)
        }
      e if e.is_hidden() && !styled =>
        blend_apart(body, straight, warning, keep_edges) catch {
          Refused(why) => raise Refused(why)
          _ => raise e
        }
      e if e.is_a_corner() && !styled =>
        blend_apart(body, straight, warning, keep_edges) catch {
          Refused(why) => raise Refused(why)
          _ =>
            blend_runs(done, draft, cuts, draft.lone_runs(straight)) catch {
              _ => raise e
            }
        }
      e => {
        guard !styled else { raise e }
        blend_runs(done, draft, cuts, draft.lone_runs(straight)) catch {
          _ => raise e
        }
      }
    }
  }
  for c in rims {
    let middle = at(draft.edges, c.1).middle()
    let now = Draft::hollow(done.body)
    let mut found : Int32? = None
    for i, e in now.edges {
      if (e.curve is Circle(..) || sectors.contains(c.1)) &&
        e.distance(middle) < 1.0e-9 {
        found = Some(i)
      }
    }
    guard found is Some(edge) else {
      raise NotCovered("a rim another blend of the same feature changes")
    }
    let next = try {
      if sectors.contains(c.1) {
        blend_sector(done.body, c.0, edge, c.2)
      } else if is_rim(now, edge) {
        blend_rim(done.body, c.0, edge, c.2, curvature~)
      } else if !is_ring(now, edge) {
        blend_meridian(done.body, c.0, edge, c.2)
      } else {
        guard !curvature else {
          raise NotCovered("a smooth round along a curved edge")
        }
        blend_ring(done.body, c.0, edge, c.2)
      }
    } catch {
      e if e.is_too_large() && !styled && is_ring(now, edge) => {
        // over the face beside it: none that has another of the step's edges
        let taken : Array[Int32] = []
        for i, from in done.faces {
          guard from is Operand(f) else {
            taken.push(i)
            continue
          }
          for o in cuts {
            let (a, b) = draft.edge_faces(o.1)
            if o.1 != c.1 && (a == f || b == f) {
              taken.push(i)
            }
          }
        }
        blend_ring(done.body, c.0, edge, c.2, past=taken) catch {
          _ => raise e
        }
      }
      e => raise e
    }
    let faces : Array[FaceFrom] = []
    for f in next.faces {
      faces.push(
        match f {
          Operand(i) => at(done.faces, i)
          _ => Blend(edge=c.1, pick=c.0)
        },
      )
    }
    done = { body: next.body, faces, warning, }
  }
  blend_runs(done, draft, cuts, canal_runs(draft, curved))
}

///|
/// The runs of `cuts` blended one after another, by the body `draft` was made of; `done`: what is
/// blended already.
fn blend_runs(
  done : Dressed,
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  runs : Array[Array[(Int32, Int32, Cut)]],
) -> Dressed raise DressError {
  let mut done = done
  for run in runs {
    let now = Draft::hollow(done.body)
    let here = run.map(c => {
      let middle = at(draft.edges, c.1).middle()
      let mut found : Int32? = None
      let straight = draft.flat_beside(c.1) is None ||
        at(draft.edges, c.1).curve is Line(..)
      for i, e in now.edges {
        if (e.curve is Line(..)) == straight && e.distance(middle) < 1.0e-9 {
          found = Some(i)
        }
      }
      guard found is Some(edge) else {
        raise NotCovered("a rim another blend of the same feature changes")
      }
      (c.0, edge, c.2)
    })
    // a chamfer that shares a face with another blend of the same feature keeps other distances
    let beside = !run.iter().all(c => c.2 is Round(_)) &&
      cuts
      .iter()
      .any(o => {
        !run.iter().any(c => c.1 == o.1) &&
        run
        .iter()
        .any(c => {
          let (a, b) = draft.edge_faces(c.1) catch { _ => return true }
          let (f, g) = draft.edge_faces(o.1) catch { _ => return true }
          a == f || a == g || b == f || b == g
        })
      })
    // a chamfer all round a ball's or a torus' circle is one band, across the wall's seam too
    let round = here
      .iter()
      .all(c => {
        guard c.2 is Flat(_, _) else { return false }
        let (a, b) = now.edge_faces(c.1) catch { _ => return false }
        [a, b]
        .iter()
        .any(f => {
          now.faces.get(f) is Some({ surface: Sphere(..) | Torus(..), .. })
        })
      })
    let next = if round {
      blend_rim_past(done.body, here, "") catch {
        _ => blend_run(done.body, here, beside~)
      }
    } else {
      blend_run(done.body, here, beside~)
    }
    let faces : Array[FaceFrom] = []
    for f in next.faces {
      faces.push(
        match f {
          Operand(i) => at(done.faces, i)
          Blend(edge~, pick~) => {
            guard place_of(here, h => h.1 == edge) is Some(k) else {
              raise Broken("a blend without its edge")
            }
            Blend(edge=at(run, k).1, pick~)
          }
          other => other
        },
      )
    }
    done = { ..done, body: next.body, faces, }
  }
  done
}

///|
/// Whether a blend is refused for being larger than the faces beside its edges.
fn DressError::is_too_large(self : DressError) -> Bool {
  match self {
    NotCovered(why) =>
      why == "a blend larger than the faces beside its edges" ||
      why == "a blend longer at its corners than its edge"
    Refused(why) => why.contains("larger than the faces beside its edges")
    Broken(_) => false
  }
}

///|
/// A chamfer's second side.
#derive(Eq, @debug.Debug)
pub(all) enum ChamferSide {
  /// As far back as the first.
  Equal
  /// Its own distance.
  Distance(Double)
  /// The angle the chamfer makes with the first face, radians.
  Angle(Double)
}

///|
/// The body with the picked edges cut flat. `distance` is taken along the face that faces up
/// most (down most with `flip`); where both do alike, along the one the edge runs back on, the
/// other with `flip`. `exact_walls`: that no step mirrored or scaled the body or read it from a
/// file. SolidCraft finds a mirrored round wall anew, with its axis off in the last digits, and by
/// those it chooses between two upright faces; without this such a chamfer is refused.
/// `whole_rims`: that no step laid a cut or a join flush with a rim of the body, so that the
/// original has each in the pieces it has here (`kept_beside_another`).
pub fn chamfer(
  body : @brep.Brep,
  picks : EdgePicks,
  distance : Double,
  side~ : ChamferSide = Equal,
  flip~ : Bool = false,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
  keep_edges~ : Bool = false,
  exact_walls~ : Bool = false,
  whole_rims~ : Bool = false,
) -> Dressed raise DressError {
  let blend = (b, face_names) => {
    chamfer_as_it_is(
      b,
      picks,
      distance,
      side~,
      flip~,
      face_names~,
      allow_nearest~,
      tangent_chain~,
      keep_edges~,
      exact_walls~,
      whole_rims~,
    )
  }
  blend(body, face_names) catch {
    // (which size goes to which side is told by the pieces, `sides_are_clear`)
    NotCovered(_) as e if side is Equal =>
      blend_whole_rims(
        body,
        picks,
        face_names,
        allow_nearest,
        tangent_chain,
        e,
        (b, names, _) => blend(b, names),
      )
    e => raise e
  }
}

///|
/// `chamfer` of the edges in the pieces that the record has.
fn chamfer_as_it_is(
  body : @brep.Brep,
  picks : EdgePicks,
  distance : Double,
  side~ : ChamferSide = Equal,
  flip~ : Bool = false,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
  keep_edges~ : Bool = false,
  exact_walls~ : Bool = false,
  whole_rims~ : Bool = false,
) -> Dressed raise DressError {
  blend_size(distance, "chamfer size", "chamfer size must be positive")
  match side {
    Equal => ()
    Distance(d) =>
      blend_size(
        d, "the chamfer's second distance", "the chamfer's second distance must be positive",
      )
    Angle(a) =>
      if !(a.is_finite() && a > 1.0e-3 && a < PI - 1.0e-3) {
        raise Refused(
          "the chamfer angle must be more than 0° and less than 180°",
        )
      }
  }
  let draft = Draft::hollow(body)
  let (edges, warning) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let picked = edges
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  let cuts : Array[(Int32, Int32, Cut)] = []
  let firsts = if side is Equal {
    edges.map(_ => -1)
  } else {
    first_faces(draft, edges.map(e => e.1), flip)
  }
  for i, e in edges {
    let (pick, edge) = e
    let cut = match side {
      Equal => Flat(distance, distance)
      _ => {
        let (along, against) = draft.edge_faces(edge)
        let na = draft.normal_of(along, edge)
        let nb = draft.normal_of(against, edge)
        let second = match side {
          Angle(angle) => {
            guard (
                at(draft.faces, along).surface is Plane(..) &&
                at(draft.faces, against).surface is Plane(..)
              ) ||
              at(draft.edges, edge).curve is (Circle(..) | Line(..)) ||
              draft.sector_caps(edge) is Some(_) else {
              raise NotCovered("a chamfer by its angle beside a curved face")
            }
            // round a circle the original bounds the faces' angle from above, by up to 0.0037 in its
            // cosine in the designs asked: next to the limit it refuses
            guard at(draft.edges, edge).curve is Line(..) ||
              @det.cos(angle) > na.dot(nb) + 5.0e-3 else {
              raise NotCovered(
                "a chamfer angle that never reaches the other face",
              )
            }
            let first = if at(firsts, i) == against { against } else { along }
            if draft.other_distance(edge, first, distance, angle) is Some(far) {
              cuts.push(
                (
                  pick,
                  edge,
                  if first == against {
                    Flat(far, distance)
                  } else {
                    Flat(distance, far)
                  },
                ),
              )
              continue
            }
            // the triangle of the corner, `distance` and `angle` against it
            let corner = PI - @det.atan2(na.cross(nb).len(), na.dot(nb))
            let last = PI - corner - angle
            guard last > 1.0e-3 else {
              raise NotCovered(
                "a chamfer angle that never reaches the other face",
              )
            }
            let first = at(firsts, i)
            let other = if first == against { along } else { against }
            if draft.second_beside_a_ball(edge, first, other, distance, angle)
              is Some(d) {
              cuts.push(
                (
                  pick,
                  edge,
                  if first == against {
                    Flat(d, distance)
                  } else {
                    Flat(distance, d)
                  },
                ),
              )
              continue
            }
            distance * @det.sin(angle) / @det.sin(last)
          }
          Distance(d) => d
          Equal => distance
        }
        if at(firsts, i) == against {
          Flat(second, distance)
        } else {
          Flat(distance, second)
        }
      }
    }
    cuts.push((pick, edge, cut))
  }
  // (two sizes that are one, or an angle that comes to the same, need no side)
  let uneven = cuts
    .iter()
    .any(c => c.2 is Flat(a, b) && (a - b).abs() > 1.0e-12 * a)
  if uneven {
    draft.sides_are_clear(picks, picked, flip, tangent_chain, exact_walls)
  }
  for c in cuts {
    if c.2 is Flat(a, b) {
      let (along, against) = draft.edge_faces(c.1)
      draft.line_runs_clear(c.1, along, against, a, b)
    }
  }
  let made = blend_all(body, cuts, warning, keep_edges) catch {
    // whole rims, each clear of the others
    NotCovered(_) as e if side is Equal &&
      cuts.length() > 1 &&
      cuts.iter().all(c => is_rim(draft, c.1)) =>
      round_apart(body, edges, [], warning, (b, picked, _) => {
        let cuts : Array[(Int32, Int32, Cut)] = picked.map(p => {
          (p.0, p.1, Flat(distance, distance))
        })
        blend_all(b, cuts, "", keep_edges)
      }) catch {
        _ => raise e
      }
    e if e.is_at_corners() && side is Equal => {
      let halves = blend_by_halves(body, cuts, warning, 3, (b, c) => {
        blend_all(b, c, "", keep_edges)
      }) catch {
        _ => raise e
      }
      guard halves is Some(made) else { raise e }
      made
    }
    e => raise e
  }
  let said = if made.warning == "" { [] } else { [made.warning] }
  let slanted = draft.on_a_slanted_cone(cuts) catch { _ => false }
  let held = draft.held_on_a_free_wall(cuts) catch { _ => false }
  let doubted = !whole_rims &&
    (draft.kept_beside_another(cuts) catch { _ => false })
  // which of two bodies the original makes there doesn't show in the record
  if doubted {
    raise NotCovered(RIM_IN_DOUBT)
  }
  let thin = draft.thin_on_a_cone(cuts) catch { _ => false }
  if thin {
    said.push(THIN_ON_A_CONE_NOTE)
  } else if slanted {
    said.push(SLANTED_CONE_NOTE)
  } else if held {
    said.push(FREE_WALL_NOTE)
  }
  { ..made, warning: said.join("; "), }
}

///|
/// Whether the blends don't fit a corner that what they take off together may still settle.
fn DressError::is_a_corner(self : DressError) -> Bool {
  self is NotCovered(why) &&
  (
    why.contains("a blend that ends where other than three faces meet") ||
    why.contains("two blends of unlike shape at one corner") ||
    why.contains("three chamfers at one corner")
  )
}

///|
/// Whether a valley's end is another matter than the ends of ridges.
fn DressError::is_at_a_valley(self : DressError) -> Bool {
  self is NotCovered(why) &&
  (
    why.contains("a ridge and a valley blended to one corner") ||
    why.contains("a blend along an arc that ends at a slanted face") ||
    why.contains("a blend that ends where its edge runs on smoothly")
  )
}

///|
/// Whether the blends reach something behind the faces beside them.
fn DressError::is_hidden(self : DressError) -> Bool {
  self is NotCovered(why) && why.contains(HIDDEN)
}

///|
/// A blend as wide as a face beside it uses up the edge along the face's far side: where another of
/// the step's edges ends on that one, the original refuses it.
fn Draft::no_ties(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Unit raise DressError {
  let met : Array[Int32] = []
  for c in cuts {
    let e = at(self.edges, c.1).ends
    met.push(e.0)
    met.push(e.1)
  }
  for c in cuts {
    // (what has no section of its own is refused where it is built)
    let s = strip_of(self, c.0, c.1, c.2, None) catch { _ => continue }
    if s.arc is Some(_) || s.bent is Some(_) {
      continue
    }
    let ends = at(self.edges, s.edge).ends
    let along = (v : Int32) => (at(self.vertices, v).point - s.start).dot(s.d)
    let (a, b) = (along(ends.0), along(ends.1))
    let (low, high) = (fmin(a, b), fmax(a, b))
    for
      side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
      let (face, into, back) = side
      for l in at(self.faces, face).loops {
        for q in l {
          let e = at(self.edges, q.edge)
          guard q.edge != s.edge &&
            e.curve is Line(..) &&
            (met.contains(e.ends.0) || met.contains(e.ends.1)) &&
            ![e.ends.0, e.ends.1].contains(ends.0) &&
            ![e.ends.0, e.ends.1].contains(ends.1) else {
            continue
          }
          let off = (v : Int32) => {
            (at(self.vertices, v).point - s.start).dot(into) - back
          }
          guard off(e.ends.0).abs() > 1.0e-7 ||
            off(e.ends.1).abs() > 1.0e-7 ||
            fmin(along(e.ends.0), along(e.ends.1)) >= high - 1.0e-7 ||
            fmax(along(e.ends.0), along(e.ends.1)) <= low + 1.0e-7 else {
            raise too_large()
          }
        }
      }
    }
  }
}
