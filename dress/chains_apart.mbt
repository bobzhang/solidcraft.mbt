// New in this port, not ported: several chains of picked edges that lie apart, blended one after
// the other. The original rolls the ball along all of them at once. Where none of the rounds
// reaches another that is the same body, and just that is checked here: together they take off
// what each of them takes off alone. (Straight edges between flat faces, and edges that end at a
// curved face beside them, an earlier round say, are left: there the original's body of all
// picks together is another than that of one after the other, by a hair.)

///|
const NOT_APART : String = "rounds along several chains of edges that reach each other"

///|
/// The picked edges by the chains they are part of: two that share a vertex are in one.
fn Draft::apart(
  self : Draft,
  picked : Array[(Int32, Int32)],
) -> Array[Array[(Int32, Int32)]] raise DressError {
  let out : Array[Array[(Int32, Int32)]] = []
  for p in picked {
    let (a, b) = at(self.edges, p.1).ends
    let mine = [p]
    let rest : Array[Array[(Int32, Int32)]] = []
    for group in out {
      let mut meets = false
      for q in group {
        let (c, d) = at(self.edges, q.1).ends
        meets = meets || a == c || a == d || b == c || b == d
      }
      if meets {
        mine.append(group)
      } else {
        rest.push(group)
      }
    }
    out.clear()
    out.append(rest)
    out.push(mine)
  }
  // in the order of the picks
  out.each(g => g.sort_by_key(p => p.0))
  out.sort_by_key(g => g.get(0).map_or(0, p => p.0))
  out
}

///|
/// The edge that `edge` of `was` still is, all of it, in this body.
fn Draft::still(
  self : Draft,
  was : Draft,
  edge : Int32,
) -> Int32 raise DressError {
  let e = at(was.edges, edge)
  let (a, b) = (
    at(was.vertices, e.ends.0).point,
    at(was.vertices, e.ends.1).point,
  )
  let middle = e.middle()
  let near = (p : @values.Vec3, q : @values.Vec3) => {
    (p - q).len() < 1.0e-9 * (1.0 + p.len())
  }
  let mut found : Int32? = None
  for i, f in self.edges {
    let c = at(self.vertices, f.ends.0).point
    let d = at(self.vertices, f.ends.1).point
    if ((near(a, c) && near(b, d)) || (near(a, d) && near(b, c))) &&
      f.distance(middle) < 1.0e-9 * (1.0 + middle.len()) {
      guard found is None else { raise NotCovered(NOT_APART) }
      found = Some(i)
    }
  }
  guard found is Some(i) else { raise NotCovered(NOT_APART) }
  i
}

///|
/// The body with each chain of `picked` rounded by `round`, which takes a body, some of its edges
/// and those of its faces that are `rounds`.
fn round_apart(
  body : @brep.Brep,
  picked : Array[(Int32, Int32)],
  rounds : Array[Int32],
  warning : String,
  round : (@brep.Brep, Array[(Int32, Int32)], Array[Int32]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let chains = draft.apart(picked)
  guard chains.length() > 1 && chains.length() <= 16 else {
    raise NotCovered(NOT_APART)
  }
  let corners = draft.corners()
  for p in picked {
    let e = at(draft.edges, p.1)
    let (a, b) = draft.edge_faces(p.1)
    let flat = (f : Int32) => at(draft.faces, f).surface is Plane(..)
    guard !(e.curve is Line(..) && flat(a) && flat(b)) else {
      raise NotCovered(NOT_APART)
    }
    for v in [e.ends.0, e.ends.1] {
      for c in at(corners, v) {
        guard c.0 == a || c.0 == b || flat(c.0) else {
          raise NotCovered(NOT_APART)
        }
      }
    }
  }
  let size = (b : @brep.Brep) => Draft::hollow(b).measure().0
  let before = size(body)
  let mut expected = before
  let mut faces = body.faces.length()
  for chain in chains {
    let alone = round(body, chain, rounds)
    guard alone.warning == "" else { raise NotCovered(NOT_APART) }
    expected += size(alone.body) - before
    faces += alone.body.faces.length() - body.faces.length()
  }
  // a round done already may stand closer to the next than the edge it took the place of: then
  // the next goes before all
  let order = chains.copy()
  let mut made : Dressed? = None
  for _ in 0..<chains.length() {
    let mut late : Int32? = None
    let mut why : DressError = NotCovered(NOT_APART)
    made = None
    for k, chain in order {
      let last = made
      let go = () => {
        match last {
          None => round(body, chain, rounds)
          Some(last) => last.round_next(draft, chain, rounds, round)
        }
      }
      made = Some(go()) catch {
        e => {
          why = e
          late = Some(k)
          None
        }
      }
      if late is Some(_) {
        break
      }
    }
    guard late is Some(k) else { break }
    guard k > 0 else { raise why }
    order.insert(0, order.remove(k))
  }
  guard made is Some(made) else { raise NotCovered(NOT_APART) }
  guard made.body.faces.length() == faces &&
    (size(made.body) - expected).abs() <= 1.0e-9 * before.abs() else {
    raise NotCovered(NOT_APART)
  }
  { ..made, warning, }
}

///|
/// One chain of picked edges rounded, by whatever route takes it.
fn round_chain(
  body : @brep.Brep,
  picked : Array[(Int32, Int32)],
  radius : Double,
  keep_edges : Bool,
  rounds : Array[Int32],
  tangent_chain : Bool,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let edges = if tangent_chain {
    chain_of(draft, picked, past_creases=true) catch {
      NotCovered(why) if why == CURVED_CHAIN =>
        return blend_rolling(body, picked, radius, "", true)
      e => raise e
    }
  } else {
    picked
  }
  blend_all(
    body,
    edges.map(e => (e.0, e.1, Round(radius))),
    "",
    keep_edges,
    rounds~,
    chained=tangent_chain,
  ) catch {
    NotCovered(why) as e if why == BETWEEN_CURVED ||
      edges.iter().any(e => draft.between_walls(e.1)) =>
      blend_rolling(body, edges, radius, "", tangent_chain) catch {
        _ => raise e
      }
    e => raise e
  }
}

///|
/// This body, made from `draft` by rounds along other chains, with one more along `chain`, whose
/// edges are `draft`'s.
fn Dressed::round_next(
  self : Dressed,
  draft : Draft,
  chain : Array[(Int32, Int32)],
  rounds : Array[Int32],
  round : (@brep.Brep, Array[(Int32, Int32)], Array[Int32]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let now = Draft::hollow(self.body)
  let edges : Array[(Int32, Int32)] = []
  for p in chain {
    edges.push((p.0, now.still(draft, p.1)))
  }
  let on_record : Array[Int32] = []
  for i, from in self.faces {
    if from is Operand(j) && rounds.contains(j) {
      on_record.push(i)
    }
  }
  let next = round(self.body, edges, on_record)
  guard next.warning == "" else { raise NotCovered(NOT_APART) }
  // each face by the body the picks were made on
  let names : Array[FaceFrom] = []
  for from in next.faces {
    names.push(
      match from {
        Operand(i) => at(self.faces, i)
        Blend(edge~, pick~) =>
          match place_of(edges, p => p.1 == edge) {
            Some(k) => Blend(edge=at(chain, k).1, pick~)
            None => Blend(edge=draft.still(now, edge), pick~)
          }
        // (these are by the body in between)
        _ => raise NotCovered(NOT_APART)
      },
    )
  }
  { ..next, faces: names, }
}
