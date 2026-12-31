// The sheets of a Form that is refined in places: the parts of its base faces' patches that its
// logical faces cover. Ported from `root_sheets` of `crates/doc/src/forms.rs` and
// `nurbs_region_sheet` of `crates/kernel-solidcore/src/tspline.rs`.

///|
/// The patches of the base faces and the sheets on them, with the leaf that each face of a sheet is
/// picked as. `None` where the patches have to follow the finest cage.
fn root_sheets(
  hierarchy : @forms.Hierarchy,
  tolerance : Double,
  placed : (@nurbs.NurbsSurface) -> @nurbs.NurbsSurface raise @forms.FormError,
) -> (@forms.Fit, Array[@brep.Brep], Array[Array[Int32]])? raise @forms.FormError {
  let (fit, regions) = (
    hierarchy.fit_root_patches(tolerance),
    hierarchy.cad_regions(),
  ) catch {
    _ => return None
  }
  let patches = fit.patches.map(placed)
  let sheets = []
  let owners = []
  for region in regions {
    let wires = region.wires.copy()
    wires.sort_by((a, b) => area(b).compare(area(a)))
    if wires.filter(w => area(w) > 0.0).length() != 1 {
      return None
    }
    let made = region_sheets(patches[region.root], wires) catch {
      _ => return None
    }
    for sheet in made {
      sheets.push(sheet)
      owners.push(Array::make(sheet.faces.length(), region.owner))
    }
  }
  Some((fit, sheets, owners))
}

///|
/// Twice what a wire encloses, negative when it runs clockwise.
fn area(wire : Array[(Double, Double)]) -> Double {
  let mut sum = 0.0
  for i, a in wire {
    let b = wire[(i + 1) % wire.length()]
    sum += a.0 * b.1 - a.1 * b.0
  }
  sum
}

///|
/// The sheets that together are a part of a patch.
fn region_sheets(
  patch : @nurbs.NurbsSurface,
  wires : Array[Array[(Double, Double)]],
) -> Array[@brep.Brep] raise @forms.FormError {
  let whole = region_sheet(patch, wires)
  if plane_of(patch) is Some(plane) {
    return [on_plane(whole, plane)]
  }
  if singular_corner(patch) is None {
    return [whole]
  }
  let domain = whole.faces[0].domain
  let ((u0, u1), (v0, v1)) = domain
  let rectangle = 2.0 * (u1 - u0) * (v1 - v0)
  if wires is [wire] &&
    (area(wire).abs() - rectangle).abs() <= 2.0e-12 * rectangle {
    return charted(patch, domain)
  }
  no(
    "a face of a refined Form that isn't a rectangle can't be finished here yet where two sides of its patch run in one line at a corner",
  )
}

///|
/// The part of a patch inside closed wires of straight lines in its parameters, as one face.
fn region_sheet(
  patch : @nurbs.NurbsSurface,
  wires : Array[Array[(Double, Double)]],
) -> @brep.Brep raise @forms.FormError {
  if wires.is_empty() ||
    wires.length() > 128 ||
    wires.any(w => w.length() < 3 || w.length() > 1024) {
    no("a trimmed region requires bounded closed wires")
  }
  let corners : Array[@values.Vec3] = []
  let numbers : Map[(Int64, Int64), Int32] = Map([])
  let number = (at : (Double, Double)) => {
    let key = (at.0.reinterpret_as_int64(), at.1.reinterpret_as_int64())
    match numbers.get(key) {
      Some(n) => n
      None => {
        let n = corners.length()
        corners.push(patch.eval(at.0, at.1))
        numbers[key] = n
        n
      }
    }
  }
  let sides = []
  let mut low = (@double.infinity, @double.infinity)
  let mut high = (@double.neg_infinity, @double.neg_infinity)
  for wire in wires {
    let loop_ : Array[Side] = []
    for i, a in wire {
      let b = wire[(i + 1) % wire.length()]
      low = (@cmp.minimum(low.0, a.0), @cmp.minimum(low.1, a.1))
      high = (@cmp.maximum(high.0, a.0), @cmp.maximum(high.1, a.1))
      let forward = if a.1 == b.1 && a.0 != b.0 {
        a.0 < b.0
      } else if a.0 == b.0 && a.1 != b.1 {
        a.1 < b.1
      } else if a.0 != b.0 && a.1 != b.1 && (a.0 + a.1 + b.0 + b.1).is_finite() {
        true
      } else {
        no("trim edges need finite distinct parameter points")
      }
      let (from, to) = if forward { (a, b) } else { (b, a) }
      let (knots, controls) = try {
        if a.0 != b.0 && a.1 != b.1 {
          patch.parameter_line(a, b)
        } else if a.1 == b.1 {
          patch.iso_curve_segment(S, a.1, (from.0, to.0))
        } else {
          patch.iso_curve_segment(T, a.0, (from.1, to.1))
        }
      } catch {
        e => no("t-spline: \{e}")
      }
      let ends = (number(from), number(to)) catch { e => no("t-spline: \{e}") }
      loop_.push({
        curve: curve_of(knots, controls),
        interval: (knots[0], knots[knots.length() - 1]),
        ends,
        forward,
        trim: (@values.vec2(from.0, from.1), @values.vec2(to.0, to.1)),
      })
    }
    sides.push(loop_)
  }
  if !(low.0 < high.0 && low.1 < high.1) {
    no("trim parameter domain is degenerate")
  }
  let tolerance = @cmp.maximum(extent(corners) * 1.0e-6, 1.0e-5)
  face_of(
    surface_of(patch),
    ((low.0, high.0), (low.1, high.1)),
    corners,
    tolerance,
    sides,
  )
}

///|
/// The diagonal of the box round some points.
fn extent(points : Array[@values.Vec3]) -> Double {
  let mut low = points[0]
  let mut high = points[0]
  for p in points {
    low = @values.vec3(
      @cmp.minimum(low.x, p.x),
      @cmp.minimum(low.y, p.y),
      @cmp.minimum(low.z, p.z),
    )
    high = @values.vec3(
      @cmp.maximum(high.x, p.x),
      @cmp.maximum(high.y, p.y),
      @cmp.maximum(high.z, p.z),
    )
  }
  low.dist(high)
}
