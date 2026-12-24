// Not a port (see error.mbt): the kept faces sorted into shells, and the shells into
// regions of material and void.

///|
/// The faces of the result, shell by shell.
priv struct Hull {
  sheets : Array[Sheet]
  volume : Double
  box : Box
  /// The shells directly inside.
  inner : Array[Int32]
}

///|
/// Shells of the faces: joined over the edges two of them share; where more meet, over the
/// wedge of material between two neighbours, each pair with its own copy of the edge.
fn Work::hulls(
  self : Work,
  sheets : Array[Sheet],
) -> Array[Hull] raise BooleanError {
  // the uses of each arc: the sheet, the loop, the position
  let uses : Map[Int32, Array[(Int32, Int32, Int32)]] = Map([])
  for i, s in sheets {
    for j, l in s.loops {
      for k, h in l {
        match uses.get(h.arc) {
          Some(u) => u.push((i, j, k))
          None => uses[h.arc] = [(i, j, k)]
        }
      }
    }
  }
  let up = Array::makei(sheets.length(), i => i)
  let join = (i : Int32, j : Int32) => {
    let (x, y) = (root(up, i), root(up, j))
    if x < y {
      up[y] = x
    } else {
      up[x] = y
    }
  }
  let crowded = []
  for id, u in uses {
    let arc = self.arcs[id]
    let ahead = (x : (Int32, Int32, Int32)) => {
      let s = sheets[x.0]
      s.loops[x.1][x.2].forward == s.forward
    }
    let plus = u.iter().filter(x => ahead(x)).count()
    if plus * 2 != u.length() {
      raise Ambiguous(
        "the faces don't close along the edge through \{show_point(arc.middle())}",
      )
    }
    if u.length() == 2 {
      join(u[0].0, u[1].0)
      continue
    }
    // round the edge by the way each face leaves it
    let (p, d, _) = arc.crv.ders(0.5 * (arc.t0 + arc.t1))
    let t = unit_or_z(d)
    let x = unit_or_z(t.any_perp())
    let y = t.cross(x)
    let around = (step : Double) => {
      let round = u.map(w => {
        let s = sheets[w.0]
        let f = self.faces[s.face]
        let n = f.srf.grad(p).scale(f.sign)
        let run = if s.loops[w.1][w.2].forward { t } else { -t }
        let into = n.cross(run)
        let into = if step > 0.0 {
          // a little way along the face, where faces that touch have parted
          let mut q = along(p, step, into)
          for _ in 0..<4 {
            q = along(q, -f.srf.dist(q), f.srf.grad(q))
          }
          q - p
        } else {
          into
        }
        (@det.atan2(into.dot(y), into.dot(x)), w)
      })
      stable_sort(round, (a, b) => a.0.compare(b.0))
      round
    }
    let tied = (round : Array[(Double, (Int32, Int32, Int32))]) => {
      let mut found = false
      for i in 0..<round.length() {
        let gap = if i > 0 {
          round[i].0 - round[i - 1].0
        } else {
          round[0].0 + TAU - round[round.length() - 1].0
        }
        if gap < SAME_WAY {
          found = true
        }
      }
      found
    }
    let mut round = around(0.0)
    if tied(round) &&
      !u.iter().any(w => self.faces[sheets[w.0].face].srf is Other(_)) {
      round = around(0.01 * dmin(arc.box.diagonal(), 1.0))
    }
    let n = round.length()
    let wedges = []
    for i in 0..<n {
      let (a, w) = round[i]
      let (b, v) = round[(i + 1) % n]
      let gap = if i + 1 < n { b - a } else { b + TAU - a }
      if gap < SAME_WAY {
        raise Ambiguous(
          "faces run together along the edge through \{show_point(arc.middle())}",
        )
      }
      if ahead(w) {
        continue
      }
      // (counter-clockwise from a face used against the edge lies its material)
      if !ahead(v) {
        raise Ambiguous(
          "the faces around the edge through \{show_point(arc.middle())} overlap",
        )
      }
      join(w.0, v.0)
      wedges.push((w, v))
    }
    crowded.push(wedges)
  }
  for wedges in crowded {
    copies(sheets, wedges, i => root(up, i))
  }
  let groups : Map[Int32, Array[Sheet]] = Map([])
  for i, s in sheets {
    let r = root(up, i)
    match groups.get(r) {
      Some(g) => g.push(s)
      None => groups[r] = [s]
    }
  }
  let out = []
  for _, g in groups {
    let box = Box::new()
    for s in g {
      for l in s.loops {
        for h in l {
          box.join(self.arcs[h.arc].box)
        }
      }
      if self.faces[s.face].srf is (Sphere(_, ..) | Spun(_) | Other(_)) {
        box.join(self.faces[s.face].box)
      }
    }
    let (volume, _) = self.measure(g, box.center())
    let volume = match self.shell_kept(g) {
      Some(true) => dmax(volume.abs(), 1.0e-30)
      Some(false) => -dmax(volume.abs(), 1.0e-30)
      None => volume
    }
    out.push({ sheets: g, volume, box, inner: [], })
  }
  out
}

///|
/// Gives each pair of faces round an edge that more than two use its own copy of it: the
/// pairs across a wedge of material (`wedges`, in turn round the edge), unless one shell would
/// then have a face with two copies; that shell's pairs are those across the empty wedges, if
/// that does better. Ported from `split_touching` of solidcore-convert/src/brep/record.rs.
fn copies(
  sheets : Array[Sheet],
  wedges : Array[((Int32, Int32, Int32), (Int32, Int32, Int32))],
  shell : (Int32) -> Int32,
) -> Unit {
  let of_shell : Map[Int32, Array[(Int32, Int32, Int32)]] = Map([])
  for w in wedges {
    let s = shell(w.0.0)
    match of_shell.get(s) {
      Some(c) => c.append([w.0, w.1])
      None => of_shell[s] = [w.0, w.1]
    }
  }
  let mut copy = 0
  for _, cycle in of_shell {
    let k = cycle.length()
    let once = (first : Int32) => {
      let pair_of : Map[Int32, Int32] = Map([])
      for i in 0..<k {
        let f = cycle[(first + i) % k].0
        if pair_of.get(f) is Some(p) && p != i / 2 {
          return false
        }
        pair_of[f] = i / 2
      }
      true
    }
    let first = if once(0) || !once(1) { 0 } else { 1 }
    for i in 0..<k {
      let z = cycle[(first + i) % k]
      let l = sheets[z.0].loops[z.1]
      l[z.2] = { ..l[z.2], copy: copy + i / 2, }
    }
    copy += k / 2
  }
}

///|
/// For a shell with a face the engine can't measure that is an operand's shell unchanged:
/// whether it bounds the result's material from the outside.
fn Work::shell_kept(self : Work, sheets : Array[Sheet]) -> Bool? {
  if !sheets.iter().any(s => self.faces[s.face].srf is Other(_)) {
    return None
  }
  let first = self.faces[sheets[0].face]
  let (id, count, outer) = first.shell
  if sheets.length() != count ||
    !sheets
    .iter()
    .all(s => {
      let f = self.faces[s.face]
      s.whole && f.op == first.op && f.shell.0 == id
    }) {
    return None
  }
  Some(outer == (sheets[0].forward == first.out))
}

///|
/// Whether a point lies inside a shell, by rays; `None` for a point on it.
fn Work::shell_holds(
  self : Work,
  h : Hull,
  p : @values.Vec3,
) -> Bool? raise BooleanError {
  if !h.box.holds(p, self.eps) {
    return Some(false)
  }
  let paths = h.sheets.map(s => {
    s.loops.map(l => self.loop_chart(self.faces[s.face], l))
  })
  // (a face that took others in reaches past its own box)
  let boxes = h.sheets.map(s => {
    let b = Box::new()
    for m in s.members {
      b.join(self.faces[m].box)
    }
    b.join(self.faces[s.face].box)
    for l in s.loops {
      for x in l {
        b.join(self.arcs[x.arc].box)
      }
    }
    b
  })
  // on it, or on one of its edges
  for i, s in h.sheets {
    let f = self.faces[s.face]
    if f.srf is Other(_) ||
      !boxes[i].holds(p, 1.0e-4) ||
      f.srf.dist(p).abs() > 1.0e-4 {
      continue
    }
    for l in s.loops {
      for x in l {
        let a = self.arcs[x.arc]
        if a.box.holds(p, 1.0e-3) && a.crv.nearest(p, a.t0, a.t1).1 < 1.0e-3 {
          return None
        }
      }
    }
    if inside_path(f.srf, paths[i], f.srf.chart(p, f.middle)) {
      return None
    }
  }
  for w in ways {
    let d = unit_or_z(@values.vec3(w.0, w.1, w.2))
    let mut odd = false
    let mut clear = true
    for i, s in h.sheets {
      let f = self.faces[s.face]
      if !boxes[i].hit(p, d) {
        continue
      }
      guard f.srf.ray(p, d) is Some(ts) else {
        clear = false
        break
      }
      for t in ts {
        if t < -1.0e-4 {
          continue
        }
        let q = along(p, t, d)
        for l in s.loops {
          for x in l {
            let a = self.arcs[x.arc]
            if a.box.holds(q, 1.0e-3) && a.crv.nearest(q, a.t0, a.t1).1 < 1.0e-3 {
              clear = false
            }
          }
        }
        if inside_path(f.srf, paths[i], f.srf.chart(q, f.middle)) {
          if t < 1.0e-4 {
            return None
          }
          odd = !odd
        }
      }
      if !clear {
        break
      }
    }
    if clear {
      return Some(odd)
    }
  }
  raise NotCovered("telling which shell a void lies in")
}

///|
/// Nests the shells: each region of material by its outer shell. The outer shells that lie
/// in no other come back.
fn Work::nest(
  self : Work,
  hulls : Array[Hull],
) -> Array[Int32] raise BooleanError {
  let n = hulls.length()
  let top = []
  if n == 1 {
    if hulls[0].volume <= 0.0 {
      raise Failed("its one shell faces inwards")
    }
    return [0]
  }
  // a shell inside another is smaller: by its box where a face can't be measured
  let rough = hulls
    .iter()
    .any(h => h.sheets.iter().any(s => self.faces[s.face].srf is Other(_)))
  let sizes = hulls.map(h => {
    if rough {
      h.box.diagonal()
    } else {
      h.volume.abs()
    }
  })
  for i, h in hulls {
    guard h.sheets.get(0) is Some(s) &&
      s.loops.get(0) is Some(l) &&
      l.get(0) is Some(x) else {
      raise Failed("a shell without edges")
    }
    let a = self.arcs[x.arc]
    let mut parent = -1
    let mut least = inf
    for j, o in hulls {
      if i != j &&
        sizes[j] < least &&
        sizes[j] > sizes[i] &&
        o.box.meets(h.box, self.eps) {
        // a point of the shell that isn't on the other one: they may touch
        let mut found = None
        // (from a point on the border of a free-form face no ray tells: another point does)
        let mut why = None
        let ask = (p : @values.Vec3) => {
          self.shell_holds(o, p) catch {
            e => {
              why = Some(e)
              None
            }
          }
        }
        for f in [0.5, 0.137, 0.861] {
          let p = a.crv.at(a.t0 + f * (a.t1 - a.t0))
          found = ask(p)
          if found is Some(_) {
            break
          }
        }
        if found is None {
          for s in h.sheets {
            let f = self.faces[s.face]
            if f.srf is Other(_) {
              continue
            }
            for
              q in inner_points(f.srf, s.loops.map(l => self.loop_chart(f, l))) {
              found = ask(f.srf.lift(q.0))
              if found is Some(_) {
                break
              }
            }
            if found is Some(_) {
              break
            }
          }
        }
        guard found is Some(inside) else {
          if why is Some(e) {
            raise e
          }
          raise NotCovered("shells that touch all over")
        }
        if inside {
          parent = j
          least = sizes[j]
        }
      }
    }
    if parent < 0 {
      if h.volume <= 0.0 {
        raise Failed("a void in no body")
      }
      top.push(i)
    } else {
      if (h.volume > 0.0) == (hulls[parent].volume > 0.0) {
        raise Failed("a shell inside another that faces the same way")
      }
      hulls[parent].inner.push(i)
    }
  }
  top
}
