// A fillet along the contact edges of a joint: every root a bead of its own, cut off at the other
// parts, the beads that touch made one body. Ported from
// `crates/feature-weld/src/weld_build/curved.rs`.

///|
/// The most reasons for a missing bead named one by one.
const MOST_REASONS = 4

///|
/// A joint as read from a weld's picks.
struct Reading {
  parts : Array[Body]
  names : Array[String]
  roots : Array[Root]
}

///|
/// A weld's beads, and what there is to tell of them.
pub(all) struct Weld {
  bodies : Array[@brep.Brep]
  notices : Array[String]
}

///|
/// The joint the picks name; `None` where they name no contact edge, or only straight edges between
/// flat faces of two parts, which are another builder's, unless `shaped` ends are asked for.
pub fn read(
  line : Array[Pick],
  parts : Array[Body],
  names : Array[String],
  all_around : Bool,
  shaped : Bool,
) -> Reading? raise Refusal {
  let edges = contact_edges(line, parts, all_around, shaped)
  let found = edges.map(edges => {
    parts,
    names,
    roots: joint_roots(parts, edges),
  })
  for part in parts {
    part.check()
  }
  found
}

///|
/// Whether part `k` is one that cuts off the bead at a root.
fn Root::cut_by(self : Root, k : Int32) -> Bool {
  k != self.rest && k != self.below
}

///|
/// How each root's bead ends: as `end`, but not where another root of the weld goes on from there;
/// and where other roots end along it.
fn Reading::ends(self : Reading, end : End) -> Array[Ends] {
  let lines = self.roots.map(r => {
    match self.parts[r.rest].curve(r.edge) {
      Some(curve) => curve.points(curve.interval.0, curve.interval.1, 64)
      None => []
    }
  })
  let tips = lines.map(line => [line[0], line[line.length() - 1]])
  let met = (p : Vec3, q : Vec3) => (q - p).len() <= TOUCH
  let out = []
  for i, line in lines {
    let own = tips[i]
    // a root that closes on itself goes on from its own end
    let goes_on = (p : Vec3) => {
      for j, other in tips {
        let near = other.filter(q => met(p, q)).length()
        if near > (if j == i { 1 } else { 0 }) {
          return true
        }
      }
      false
    }
    let shape = (p : Vec3) => if goes_on(p) { None } else { Some(end) }
    // twice the touch: a curved root bows off the steps it is read in
    let along = (p : Vec3) => {
      if own.any(q => met(p, q)) {
        return false
      }
      for k in 1..<line.length() {
        if off_stretch(p, line[k - 1], line[k]) <= 2.0 * TOUCH {
          return true
        }
      }
      false
    }
    let root = self.roots[i]
    let place = (part : Int32) => {
      if !root.cut_by(part) {
        return None
      }
      let mut n = 0
      for k in 0..<part {
        if root.cut_by(k) {
          n += 1
        }
      }
      Some(n)
    }
    let seats = []
    let meets = []
    for j, other in tips {
      let next = self.roots[j]
      if other.any(q => own.any(p => met(p, q))) &&
        place(next.below) is Some(k) &&
        !seats.contains((k, next.support_face)) {
        seats.push((k, next.support_face))
      }
      if j != i {
        meets.append(other.filter(along))
      }
    }
    out.push({ shapes: (shape(own[0]), shape(own[1])), meets, seats, })
  }
  out
}

///|
/// The beads of `size` along the joint, their free ends shaped as `end`.
pub fn Reading::weld(
  self : Reading,
  size : Size,
  end : End,
) -> Weld raise Refusal {
  let covers = self.parts.map(Cover::new)
  let ends = self.ends(end)
  let bodies = []
  let missing : Array[(String, Array[String])] = []
  let mut length = 0.0
  let mut covered = 0.0
  for i, root in self.roots {
    let others = []
    for k, cover in covers {
      if root.cut_by(k) {
        others.push(cover)
      }
    }
    let joint = {
      wall: self.parts[root.rest],
      wall_face: root.wall,
      edge: root.edge,
      seat: self.parts[root.below],
      seat_face: root.support_face,
      others,
    }
    let bead = try {
      let sewn = fillet_sewn(joint, size, ends[i])
      length += sewn.bead.stats.length
      covered += sewn.bead.stats.covered
      sewn.trimmed(others)
    } catch {
      // the original's kernel may do what this one doesn't
      Sew(why) | Layout(why) => raise NotCovered("a bead here (\{why})")
      NotCovered(_) as why => raise why
      why => {
        let name = "\{self.names[root.rest]} edge \{root.edge}"
        let why = why.message()
        match missing.iter().find_first(m => m.0 == why) {
          Some(m) => m.1.push(name)
          None => missing.push((why, [name]))
        }
        continue
      }
    }
    if bead.notices.any(n => n.has_prefix(HOLLOW_LEFT)) {
      raise NotCovered("a bead that runs into the hollow of a part")
    }
    bodies.append(bead.bodies)
  }
  let notices = self.refusals(missing)
  if bodies.is_empty() {
    raise Nothing(
      notices.get(0).unwrap_or("no root of the joint carries a bead"),
    )
  }
  let bodies = joined(bodies)
  if length - covered > 1.0 {
    notices.push(
      "\{fixed(length - covered, 0)} mm of the \{fixed(length, 0)} mm of root under these beads carries none (a gap in a bead, or a stretch that was not built).",
    )
  }
  if !(end is Square) && ends.all(e => e.shapes is (None, None)) {
    notices.push(
      "This weld runs all the way round: it has no ends to taper or round.",
    )
  }
  { bodies, notices, }
}

///|
/// The roots with no bead, by reason: the reason most of them have first.
fn Reading::refusals(
  self : Reading,
  missing : Array[(String, Array[String])],
) -> Array[String] {
  missing.sort_by((a, b) => {
    match b.1.length().compare(a.1.length()) {
      0 => a.0.compare(b.0)
      c => c
    }
  })
  let out = []
  let mut rest = 0
  for i, one in missing {
    let (why, names) = one
    if i < MOST_REASONS {
      out.push(
        "No bead on \{names.length()} of \{self.roots.length()} roots (\{names.join(", ")}): \{why}.",
      )
    } else {
      rest += names.length()
    }
  }
  if rest > 0 {
    out.push("No bead on \{rest} more roots, for other reasons.")
  }
  out
}

///|
/// The beads as whole shapes: those that touch united into one body.
fn joined(bodies : Array[@brep.Brep]) -> Array[@brep.Brep] raise Refusal {
  let out = bodies.map(b => (b, edge_box(b)))
  let apart = (a : (Vec3, Vec3)?, b : (Vec3, Vec3)?) => {
    guard a is Some((lo, hi)) && b is Some((lo2, hi2)) else { return false }
    lo.x > hi2.x + TOUCH ||
    lo2.x > hi.x + TOUCH ||
    lo.y > hi2.y + TOUCH ||
    lo2.y > hi.y + TOUCH ||
    lo.z > hi2.z + TOUCH ||
    lo2.z > hi.z + TOUCH
  }
  let mut again = true
  while again && out.length() > 1 {
    again = false
    let mut i = 1
    while i < out.length() {
      let mut into = None
      for j in 0..<i {
        if apart(out[j].1, out[i].1) {
          continue
        }
        let lumps = made(() => {
          match @boolean.boolean(out[j].0, out[i].0, Union).body {
            Some(brep) => @boolean.lumps(brep)
            None => []
          }
        })
        if lumps is [whole] {
          into = Some((j, whole.brep))
          break
        }
      }
      if into is Some((j, whole)) {
        out[j] = (whole, edge_box(whole))
        out.remove(i) |> ignore
        again = true
      } else {
        i += 1
      }
    }
  }
  out.map(one => one.0)
}
