// A patch between two boundary curves. Ported from crates/kernel-solidcore/src/boundary.rs, with
// `bridge` of crates/kernel-solidcore/src/bridge.rs on the port's `bridged` (blend.mbt).

///|
/// The most stations a boundary of a patch may carry.
const MAX_BOUNDARY_STATIONS : Int32 = 512

///|
/// A station of a boundary: the unit direction the patch leaves it in, and the curvature vector
/// and its change there of the surface it continues.
pub(all) struct PatchStation {
  p : @values.Vec3
  leave : @values.Vec3
  bend : @values.Vec3
  bend_change : @values.Vec3
}

///|
/// A boundary of a patch, and how much of the surface across it the patch repeats: 0 (G0) to 3.
pub(all) struct PatchBoundary {
  stations : Array[PatchStation]
  order : Int32
}

///|
fn PatchBoundary::length(self : PatchBoundary) -> Double {
  let mut length = 0.0
  for i in 1..<self.stations.length() {
    length += self.stations[i - 1].p.dist(self.stations[i].p)
  }
  length
}

///|
/// Everything a patch refuses before any geometry is built.
fn check_boundaries(
  boundaries : Array[PatchBoundary],
  crown : Double,
  samples : Int32,
) -> Unit raise SurfacesError {
  let n = boundaries.length()
  if n < 2 || n > 4 {
    raise Refused("a boundary patch joins 2 to 4 boundaries, \{n} given")
  }
  if samples < 2 || samples > MAX_BOUNDARY_STATIONS {
    raise Refused(
      "a boundary patch needs 2 to \{MAX_BOUNDARY_STATIONS} stations per boundary, \{samples} given",
    )
  }
  if !(crown >= -0.9 && crown <= 3.0) {
    raise Refused("a boundary patch's crown must be between -0.9 and 3")
  }
  for i, b in boundaries {
    if b.stations.length() != samples {
      raise Refused(
        "boundary \{i} carries \{b.stations.length()} stations, not the \{samples} every boundary of a patch needs",
      )
    }
    for f in b.stations {
      if ![f.p, f.leave, f.bend, f.bend_change].all(v => v.is_finite()) {
        raise Refused("boundary \{i} has a station that is not finite")
      }
      if @geom.Vec3Geom::normalized(f.leave) is None {
        raise Refused("boundary \{i} has a station with no leave direction")
      }
    }
    if !(b.length() > 1.0e-9) {
      raise Refused(
        "boundary \{i} has no length: a patch needs a curve, not a single point",
      )
    }
  }
  if n >= 3 {
    let scale = boundaries.fold(init=1.0, (s, b) => fmax(s, b.length()))
    let tol = scale * 1.0e-4 + 1.0e-9
    for i, a in boundaries {
      let b = boundaries[(i + 1) % n]
      let gap = a.stations[samples - 1].p.dist(b.stations[0].p)
      if gap > tol {
        raise Refused(
          "boundary \{i} ends and boundary \{(i + 1) % n} starts \{places(gap, 6)} mm apart: the boundaries of a loop must run on into one another",
        )
      }
    }
  }
}

///|
/// One face that meets each of two boundaries of `samples` stations at the continuity its order
/// asks for, `crown` shaping the middle without touching either. Three or four are refused, as
/// the original refuses them. The face comes from no other.
pub fn boundary_patch(
  boundaries : Array[PatchBoundary],
  crown : Double,
  samples : Int32,
) -> Made raise SurfacesError {
  check_boundaries(boundaries, crown, samples)
  guard boundaries is [a, b] else {
    raise Refused(
      "not supported yet: a patch through \{boundaries.length()} boundaries — a three- or four-sided patch needs a Gregory-type corner (issue #763); give two boundaries, which is the bridge this builds exactly",
    )
  }
  for k in [a.order, b.order] {
    if k < 0 || k > 3 {
      raise NotCovered("a patch of this continuity")
    }
  }
  let leaving = (b : PatchBoundary) => {
    b.stations.map(s => {
      (
        { p: s.p, way: s.leave, bend: s.bend, bend_change: s.bend_change, } :
        Leaving)
    })
  }
  let (u_knots, net) = bridged(
    leaving(a),
    leaving(b),
    {
      conditions: (a.order + 1, b.order + 1),
      crown: (crown, crown),
      align: None,
      seam: None,
    },
    false,
  )
  match flat_sheet(net) {
    Some(made) => made
    None => {
      let n = at(net, 0).length() - 1
      let v_knots = [..Array::make(n + 1, 0.0), ..Array::make(n + 1, 1.0)]
      spline_sheet(u_knots, v_knots, net)
    }
  }
}
