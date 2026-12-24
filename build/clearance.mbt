// The clearance of a cut by bodies: each tool is grown by it before it cuts. Ported from
// `grown_cut_tools` of crates/doc/src/eval.rs, `offset_tool` of
// crates/kernel-solidcore/src/polyhedron.rs and `offset_round_edges` of
// crates/kernel-solidcore/src/blend.rs. A rolling offset is made there in one; here it is the
// sharp one with its open edges rounded, the same solid.

///|
/// How much a cut's tools grow, and how.
priv struct Clearance {
  offset : Double
  /// The radius of the rounds, `None` where the faces are extended until they meet.
  round : Double?
  /// Only the faces at these points.
  faces : Array[@values.Vec3]
}

///|
/// The clearance a combine asks for, `None` when its tools cut as they are.
fn Run::clearance(
  self : Run,
  f : Feature,
  operation : String,
) -> Clearance? raise Failure {
  guard field(f.fields, "offset") is Some(_) else { return None }
  if operation != "cut" {
    raise Invalid("an offset is only for a cut")
  }
  let offset = self.length_of(f, "offset")
  if offset == 0.0 {
    return None
  }
  let own_radius = field(f.fields, "offset_radius") is Some(_)
  let round = match f.text("offset_edges", "sharp") {
    "round" =>
      Some(
        if own_radius {
          self.length_of(f, "offset_radius")
        } else {
          offset.abs()
        },
      )
    _ => {
      if own_radius {
        raise Invalid(
          "a rounding radius is only for an offset with round edges",
        )
      }
      None
    }
  }
  if !(@values.is_finite(offset) &&
    offset.abs() > 1.0e-9 &&
    offset.abs() <= 1.0e6) {
    raise Kernel("the offset distance must be non-zero and at most 1e6 mm")
  }
  if round is Some(r) && !(@values.is_finite(r) && r > 1.0e-9 && r <= 1.0e6) {
    raise Kernel("the rounding radius must be positive and at most 1e6 mm")
  }
  Some({ offset, round, faces: points_of(f, "offset_faces"), })
}

///|
fn Clearance::key(self : Clearance) -> String {
  let round = self.round.map_or("", bits)
  let at = self.faces.map(p => "\{bits(p.x)},\{bits(p.y)},\{bits(p.z)}")
  "\{bits(self.offset)}:\{round}:\{at.join(";")}"
}

///|
/// Which faces of each tool grow: those picked, each on the tool it is nearest; every one where
/// none is picked. A tool with none of them cuts as it is.
fn Clearance::picked(
  self : Clearance,
  tools : Array[Shape],
) -> Array[Array[Int32]] raise Failure {
  let far = p => {
    tools.map(tool => {
      guard tool.brep is Some(brep) else { return (@double.infinity, 0) }
      let mut best = (@double.infinity, 0)
      for i, d in face_distances(brep, p) {
        if d < best.0 {
          best = (d, i)
        }
      }
      best
    })
  }
  let out = tools.map(_ => [])
  for p in self.faces {
    let mut found : (Double, Int32, Int32)? = None
    for k, near in far(p) {
      if near.0 < @double.infinity && !(found is Some((d, _, _)) && d <= near.0) {
        found = Some((near.0, k, near.1))
      }
    }
    guard found is Some((d, k, face)) &&
      tools[k].brep is Some(brep) &&
      d <= exact_size(brep) * 1.0e-3 + 1.0e-6 else {
      raise Invalid(
        "no tool face at (\{thousandths(p.x)}, \{thousandths(p.y)}, \{thousandths(p.z)}) to offset",
      )
    }
    if !out[k].contains(face) {
      out[k].push(face)
    }
  }
  out
}

///|
/// `tool` with `faces` of it moved out, those around them extended or trimmed to meet them.
fn Run::grown(
  self : Run,
  f : Feature,
  tool : Shape,
  faces : Array[Int32],
  by : Clearance,
) -> Shape raise Failure {
  guard tool.brep is Some(brep) else {
    raise NotCovered("a body this step works on")
  }
  let list = faces.map(i => i.to_string()).join(",")
  self.one("grown|\{f.id}|\{tool.revision}|\{by.key()}|\{list}", () => {
    let made = @faces.offset_faces(
      brep,
      faces,
      by.offset,
      apart=divided_faces(tool.faces),
    ) catch {
      e => raise faces_failure(e, "growing a tool:")
    }
    let names = edited_names(
      tool,
      made.body,
      made.faces,
      self.document.format >= 29,
      f.id,
    )
    guard by.round is Some(radius) else {
      return Shape::new(Some(made.body), names)
    }
    let moved = made.faces.map(from => from.any(i => faces.contains(i)))
    let open = opened_edges(made.body, moved, by.offset > 0.0)
    if open.is_empty() {
      return Shape::new(Some(made.body), names)
    }
    let rounded = @dress.fillet(
      made.body,
      @dress.EdgePicks::at(open),
      radius,
      tangent_chain=false,
    ) catch {
      e => raise dress_failure(e, "rounding a tool's clearance:")
    }
    let names = rounded.faces.map(from => {
      if from is Operand(i) && names.get(i) is Some(name) {
        name
      } else {
        FaceName::unverified("")
      }
    })
    Shape::new(Some(rounded.body), names)
  })
}

///|
/// The middles of the edges between moved faces that the move opens: the convex ones of a body
/// grown, the concave ones of one shrunk. Smooth edges have no corner to round.
fn opened_edges(
  brep : @brep.Brep,
  moved : Array[Bool],
  grown : Bool,
) -> Array[@values.Vec3] {
  let out = []
  for i, edge in brep.edges {
    guard edge.uses is [a, b] &&
      a.face != b.face &&
      moved.get(a.face) == Some(true) &&
      moved.get(b.face) == Some(true) &&
      !is_smooth_edge(brep, i) &&
      is_convex_edge(brep, i) == Some(grown) else {
      continue
    }
    out.push(curve_point(edge, (edge.interval.0 + edge.interval.1) / 2.0))
  }
  out
}

///|
/// Whether the material at the middle of an edge spans less than a half turn.
fn is_convex_edge(brep : @brep.Brep, i : Int32) -> Bool? {
  let edge = brep.edges[i]
  let (t0, t1) = edge.interval
  let t = (t0 + t1) / 2.0
  let p = curve_point(edge, t)
  let step = (t1 - t0) * 1.0e-4
  guard (curve_point(edge, t + step) - curve_point(edge, t - step)).normalized()
    is Some(way) else {
    return None
  }
  let sides = edge.uses.filter_map(u => {
    guard brep.faces.get(u.face) is Some(face) &&
      face.loops.get(u.loop_) is Some(Edges(edges~)) &&
      edges.get(u.position) is Some(use_) &&
      outward(face, true, use_, p, t) is Some(normal) else {
      return None
    }
    let forward = brep.shells
      .iter()
      .any(shell => {
        shell is Faces(faces~, ..) &&
        faces.any(o => o.face == u.face && o.forward)
      })
    // The face lies to the left of its loop, seen from the side its surface's normal is on.
    let into = normal.cross(if use_.forward { way } else { -way })
    Some((into, if forward { normal } else { -normal }))
  })
  guard sides is [a, b] else { return None }
  Some(b.1.dot(a.0) < 0.0)
}
