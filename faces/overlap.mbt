// New in this port, not ported: a flat face moved outwards until an opening in it runs out over
// its rim, or leaves it. The layer it adds is built as two solids that are each sound, the one
// within the rim and the one within the opening's walls, and the second is cut from the first.

///|
const RUNS_OVER : String = "a move by which one edge of a face runs over another"

///|
const OPENING_LEAVES : String = "a move by which an opening leaves its face"

///|
/// The rim with the edges and the corners of one loop alone.
fn Rim::of_loop(
  self : Rim,
  model : Model,
  l : Array[MUse],
) -> Rim raise FacesError {
  let points : Map[Int32, @values.Vec3] = Map([])
  let paths : Map[Int32, Curved] = Map([])
  for u in l {
    guard self.paths.get(u.edge) is Some(path) else {
      raise Broken("a loop's edge")
    }
    paths[u.edge] = path
    let ends = model.edge(u.edge).ends
    for v in [ends.0, ends.1] {
      if self.points.get(v) is Some(p) {
        points[v] = p
      }
    }
  }
  { points, paths, rails: Map([]), steps: [], closed: false, }
}

///|
/// The layer between the flat face `i` and its place `d` further out within its loop `k`: the
/// rim's, or what fills an opening.
fn layer(
  body : @brep.Brep,
  i : Int32,
  k : Int32,
  d : Double,
  opening : Bool,
) -> Plug raise FacesError {
  let model = Model::of(body)
  let movers : Map[Int32, Mover] = Map([])
  movers[i] = Mover::offset(model.face(i), d)
  let scale = model.size + d
  let rim = model.rim(movers, scale, false) catch {
    FacesError::Refused(s) => raise FacesError::Refused(s)
    FacesError::Unsupported(s) => raise FacesError::Unsupported(s)
    Event(s) => raise Unsupported("a move so far that \{s}")
    _ => raise Broken("a move")
  }
  if !rim.steps.is_empty() || rim.closed {
    raise Unsupported(RUNS_OVER)
  }
  let f = model.face(i)
  let l = f.loops[k]
  let rim = rim.of_loop(model, l)
  if opening {
    // the material is what the opening was
    let turned = l.map(u => ({ ..u, forward: !u.forward, pcurve: None, } : MUse))
    turned.rev_in_place()
    f.loops = [turned]
    let users = model.users()
    let walls : Array[Int32] = []
    for u in l {
      for g in at(users, u.edge) {
        if g != i && !walls.contains(g) {
          walls.push(g)
        }
      }
    }
    for g in walls {
      let w = model.face(g)
      model.faces[g] = Some({ ..w, out: !w.out, })
    }
  } else {
    f.loops = [l]
  }
  model.plug(rim, movers, true, scale)
}

///|
/// The body with the flat face `i` moved out by `d` over the openings in it, where those run
/// over its rim but not over each other: `why` it wasn't made with its own edges.
fn offset_over_rim(
  body : @brep.Brep,
  i : Int32,
  d : Double,
  why : FacesError,
) -> Edited raise FacesError {
  let model = Model::of(body)
  let f = model.face(i)
  guard f.sup is Plane(_, _) && d > 0.0 && f.loops.length() > 1 else {
    raise why
  }
  let movers : Map[Int32, Mover] = Map([])
  movers[i] = Mover::offset(f, d)
  model.followers(movers, d)
  if movers.length() > 1 {
    raise why
  }
  let sheet = model.sheet(f)
  let mut outer : Int32? = None
  for k, l in sheet.loops {
    if turned_area(l) > 0.0 {
      if outer is Some(_) {
        raise why
      }
      outer = Some(k)
    }
  }
  guard outer is Some(outer) else { raise why }
  let mut plug = layer(body, i, outer, d, false)
  let fills = []
  for k in 0..<f.loops.length() {
    if k != outer {
      fills.push(layer(body, i, k, d, true))
    }
  }
  // two openings that run into each other: the original refuses those
  for a in 0..<fills.length() {
    for b in 0..<a {
      if met(fills[a].body, fills[b].body) {
        raise why
      }
    }
  }
  for fill in fills {
    let made = joined_bodies(plug.body, fill.body, Difference, why)
    let from = []
    let want = []
    let have = []
    for o in made.origins {
      guard o.faces.get(0) is Some((side, k)) else {
        raise Broken("a layer's face")
      }
      let (p, turn) = if side == 0 { (plug, 1.0) } else { (fill, -1.0) }
      let list : Array[Int32] = []
      for x in o.faces {
        for j in at(if x.0 == 0 { plug.from } else { fill.from }, x.1) {
          if !list.contains(j) {
            list.push(j)
          }
        }
      }
      from.push(list)
      want.push(at(p.want, k) * turn)
      have.push(at(p.have, k) * turn)
    }
    guard made.body is Some(b) else { raise why }
    plug = { body: b, from, want, have, }
  }
  let made = apply_plug(body, plug, true)
  made.check_apart(model, movers)
  made.whole()
}

///|
fn joined_bodies(
  a : @brep.Brep,
  b : @brep.Brep,
  op : @boolean.Op,
  why : FacesError,
) -> @boolean.Result raise FacesError {
  @boolean.boolean(a, b, op) catch {
    _ => raise why
  }
}

///|
fn met(a : @brep.Brep, b : @brep.Brep) -> Bool {
  let both = Some(@boolean.boolean(a, b, Intersection)) catch { _ => None }
  !(both is Some({ body: None, .. }))
}
