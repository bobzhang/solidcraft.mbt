// Splitting faces that `faces` leaves alone, those on spline and turned surfaces, by the cut
// that trims sheets: `split_faces` of crates/kernel-solidcore/src/splitface.rs.

///|
/// `body` with its faces `picked` split where `tool` crosses them; as `@faces.split_faces`.
pub fn split_faces(
  body : @brep.Brep,
  picked : Array[Int32],
  tool : @faces.SplitTool,
) -> @faces.Split raise SurfacesError {
  let net = Net::of(body, 0)
  if picked.is_empty() ||
    picked.iter().any(f => f < 0 || f >= net.faces.length()) {
    raise Refused("no such face")
  }
  let tol = net.edge_tol(body.tolerance)
  let (groups, side, tol) : (
    Array[Array[ToolFace]],
    (@values.Vec3) -> Array[Int32] raise SurfacesError,
    Double,
  ) = match tool {
    Plane(p) => {
      guard frame_ok(p) else {
        raise NotCovered("a cutting plane whose axes are not square units")
      }
      let n = unit_of(p.normal())
      let t : ToolFace = {
        support: Plane(p.origin, n),
        chart: Flat(p.origin, p.x, p.y),
        bound: None,
      }
      ([[t]], q => [sign_of((q - p.origin).dot(n), tol)], tol)
    }
    Face(b, i) => {
      let t = face_tool(b, i)
      // which side of its surface the face looks to
      let own = Net::of(b, 1)
      let f = at(own.faces, i)
      let own_chart = f.any_chart()
      let q = own_chart.own(own_chart.find(own.inner_point(f)))
      let (p, su, sv) = surface_at(f.parameters(), q.x, q.y)
      let n = unit_of(su.cross(sv))
      let n = if f.forward { n } else { -n }
      let step = 1.0e-3 * fmax(own.size(), 1.0e-3)
      let ahead = t.support.field(p + n.scale(step)) > 0.0
      let tol = fmax(tol, meeting_tol(body, b))
      (
        [[t]],
        q => {
          t.support.sure(q)
          let s = sign_of(t.support.field(q), tol)
          [if ahead { s } else { -s }]
        },
        tol,
      )
    }
    Curves(plane, chains, along) => {
      let tools = net.swept_curves(plane, chains, along)
      (
        tools.curves.map(c => c.1),
        q => Array::makei(tools.curves.length(), k => tools.side(k, q)),
        tol,
      )
    }
  }
  let mut parted : Parted? = None
  for g in groups {
    parted = Some(net.cut_by(g, tol, after?=parted, only=picked))
  }
  guard parted is Some(parted) else { raise Refused(NOT_CROSSED) }
  let count = Array::make(body.faces.length(), 0)
  for s in parted.source {
    put(count, s, at(count, s) + 1)
  }
  if parted.cut == 0 {
    if parted.loose {
      raise NotCovered("a split line that ends inside a face")
    }
    raise Refused(NOT_CROSSED)
  }
  let sides = net.faces.mapi((i, f) => {
    if at(count, at(parted.source, i)) > 1 {
      side(net.inner_point(f))
    } else {
      []
    }
  })
  // the lines still used
  let used = net.uses()
  let lines = []
  for e in parted.seams.keys() {
    if at(used, e) > 0 {
      lines.push(at(net.edges, e).samples(16).map(s => s.1))
    }
  }
  let made = net.made()
  // the pieces are the face
  let measured = (b : @brep.Brep) => {
    @tess.measure(b) catch {
      e => raise Broken(e.message())
    }
  }
  let (was, now) = (measured(body), measured(made.body))
  if !((was.area - now.area).abs() <= 1.0e-6 * was.area) {
    raise NotCovered("a split whose pieces don't add up to the face")
  }
  {
    body: made.body,
    faces: parted.source,
    missed: picked.filter(f => at(count, f) == 1),
    sides,
    lines,
  }
}

///|
fn sign_of(d : Double, tol : Double) -> Int32 {
  if d.abs() <= tol {
    0
  } else if d > 0.0 {
    1
  } else {
    -1
  }
}
