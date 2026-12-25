// Untrim: the tests of crates/kernel-solidcore/src/surface_untrim.rs. Left out: the two on a cylinder read from a
// STEP file and the one on an imported plate (no reader is in reach of this package).

///|
const PI : Double = 3.141592653589793

///|
extend @values.Vec3 with @geom.Vec3Geom::{dist}

///|
fn drilled_plate() -> @brep.Brep raise {
  block(
    {
      outer: rect(0.0, 0.0, 40.0, 20.0).outer,
      holes: [10.0, 20.0, 30.0].map(x => {
        @profile.Loop2Geom::reversed(@values.Loop2::circle(v(x, 10.0), 2.0))
      }),
    },
    0.0,
    2.0,
  )
}

///|
/// The faces of `b` on one surface with the nearest to `p`: one face to the original.
fn one_face(b : @brep.Brep, p : @values.Vec3) -> Array[Int32] raise {
  let far = @faces.distances(b, p)
  let mut best = 0
  for i, d in far {
    if d < far[best] {
      best = i
    }
  }
  @faces.same_surface(b, [best])
}

///|
fn copied_faces(
  b : @brep.Brep,
  points : Array[@values.Vec3],
) -> @brep.Brep raise {
  let own = []
  for p in points {
    own.append(one_face(b, p))
  }
  let kept = (i : Int32) => {
    if own.contains(i) {
      Some(
        (
          { origins: [Face(operand=0, face=i)], change: Kept, } :
          @brep.FaceHistory),
      )
    } else {
      None
    }
  }
  @surfaces.open_sheet(b, kept).body
}

///|
fn untrimmed(
  b : @brep.Brep,
  p : @values.Vec3,
  holes? : Array[@values.Vec3],
  outer~ : @surfaces.UntrimOuter = Kept,
  in_place~ : Bool = false,
) -> @brep.Brep raise {
  let made = @surfaces.untrim(b, one_face(b, p), holes, outer, in_place, 50.0)
  made.body.validate_built()
  assert_true(made.faces.any(f => f.change is Modified))
  made.body
}

///|
fn holes_in(b : @brep.Brep) -> Int32 {
  b.faces.map(f => f.loops.length() - 1).fold(init=0, (a, n) => a + n)
}

///|
fn has_area(b : @brep.Brep, want : Double, part : Double) -> Unit raise {
  let a = @tess.measure(b).area
  assert_true((a - want).abs() <= part * want, msg="\{a} is not \{want}")
}

///|
fn cut_by(
  b : @brep.Brep,
  origin : @values.Vec3,
  normal : @values.Vec3,
  keep : @values.Vec3,
) -> @brep.Brep raise {
  guard @geom.plane_from_normal(origin, normal) is Some(plane) else {
    fail("no plane")
  }
  @surfaces.trim(b, Plane(plane), Side(keep)).body
}

///|
test "plate_with_three_holes_untrimmed_to_its_rectangle" {
  let b = drilled_plate()
  let top = p3(5.0, 5.0, 2.0)
  let all = untrimmed(b, top)
  assert_eq((all.faces.length(), holes_in(all), all.edges.length()), (1, 0, 4))
  has_area(all, 800.0, 1.0e-9)
  let one = untrimmed(b, top, holes=[p3(22.0, 10.0, 2.0)])
  assert_eq(holes_in(one), 2)
  has_area(one, 800.0 - 8.0 * PI, 1.0e-9)
  assert_eq(holes_in(b), 6)
  let why = (p, holes : Array[@values.Vec3]?) => {
    let own = one_face(b, p)
    refusal(() => @surfaces.untrim(b, own, holes, Kept, false, 50.0))
  }
  assert_eq(
    why(p3(20.0, 0.0, 1.0), None),
    "the face has no holes to remove (restore its outer boundary instead)",
  )
  assert_eq(why(top, Some([top])), "no hole of the face at a picked point")
  assert_eq(
    why(top, Some([])),
    "nothing to untrim: pick holes to remove or restore the outer boundary",
  )
  assert_eq(
    refusal(() => @surfaces.untrim(b, [99], None, Kept, false, 50.0)),
    "the body has no such face",
  )
}

///|
test "a_trimmed_cylinder_face_is_restored_to_its_full_span" {
  let sheet = arc_sheet(PI, 20.0)
  let on = p3(0.0, 10.0, 1.0)
  let cut = cut_by(sheet, p3(0.0, 0.0, 15.0), p3(0.0, 0.5, 1.0), on)
  assert_eq(cut.faces.length(), 1)
  has_area(cut, 150.0 * PI - 100.0, 1.0e-6)
  assert_eq(
    refusal(() => @surfaces.untrim(cut, [0], None, Kept, false, 50.0)),
    "the face has no holes to remove (restore its outer boundary instead)",
  )
  let restored = untrimmed(cut, on, outer=Span)
  assert_eq((restored.faces.length(), holes_in(restored)), (1, 0))
  has_area(restored, 150.0 * PI, 1.0e-9)
  let (lo, hi) = corners(restored)
  assert_true(lo.z.abs() < 1.0e-9 && (hi.z - 15.0).abs() < 1.0e-6)
}

///|
fn cone_piece() -> @brep.Brep raise {
  @surfaces.revolve_sheet(
    @values.plane_xz,
    [[Line(a=v(5.0, 0.0), b=v(10.0, 10.0))]],
    v(0.0, 0.0),
    v(0.0, 1.0),
    0.0,
    1.0,
  ).body
}

///|
test "a_trimmed_cone_face_is_restored_to_its_span" {
  let (s, c) = @det.sin_cos(0.25)
  let on = p3(5.0 * c, 5.0 * s, 0.0)
  let cut = cut_by(cone_piece(), p3(0.0, 0.0, -8.0), p3(0.0, -0.5, 1.0), on)
  let restored = untrimmed(cut, p3(5.5 * c, 5.5 * s, -1.0), outer=Span)
  has_area(restored, 125.0.sqrt() * 5.6, 1.0e-6)
  let (lo, hi) = corners(restored)
  assert_true((lo.z + 8.0).abs() < 1.0e-6 && hi.z.abs() < 1.0e-6)
}

///|
/// The face an arc about (`off`, 0) of radius `r` sweeps about z, over the angles `turn` in `y >= 0`. The
/// original copies a ball's or a ring's whole face and cuts it at y = 0; one made of closed halves is a solid here.
fn round_piece(
  off : Double,
  r : Double,
  start : Double,
  sweep : Double,
  turn : Double,
) -> @brep.Brep raise {
  @surfaces.revolve_sheet(
    { origin: p3(0.0, 0.0, 0.0), x: p3(1.0, 0.0, 0.0), y: p3(0.0, 0.0, 1.0), },
    [[Arc(center=v(off, 0.0), radius=r, start~, sweep~)]],
    v(0.0, 0.0),
    v(0.0, 1.0),
    0.0,
    -turn,
  ).body
}

///|
test "a_torus_face_cut_at_one_side_is_restored_whole" {
  let on = p3(0.0, 13.0, 0.0)
  let face = round_piece(10.0, 3.0, -1.0, 2.0, 2.0)
  let before = @tess.measure(face).area
  let cut = cut_by(face, p3(12.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), on)
  assert_true(@tess.measure(cut).area < before * 0.99)
  has_area(untrimmed(cut, on, outer=Span), before, 1.0e-6)
}

///|
test "a_free_form_face_is_restored_to_its_surfaces_bounds" {
  // the saddle z = x y / 10 between straight lines
  let line = (label, a, b) => {
    (
      { label, source: Points([a, b]), continuity: 0, strength: 1.0, } :
      @surfaces.BoundaryCurve)
  }
  let c = [
    p3(0.0, 0.0, 0.0),
    p3(10.0, 0.0, 0.0),
    p3(10.0, 10.0, 10.0),
    p3(0.0, 10.0, 0.0),
  ]
  let saddle = @surfaces.boundary_surface(
      [line("a", c[0], c[1]), line("b", c[3], c[2])],
      [line("c", c[0], c[3]), line("d", c[1], c[2])],
    ).body
  let on = p3(1.0, 5.0, 0.5)
  let half = cut_by(saddle, p3(5.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), on)
  assert_true((corners(half).1.x - 5.0).abs() < 1.0e-9)
  let whole = untrimmed(half, on, outer=Span)
  let (lo, hi) = corners(whole)
  assert_true(lo.dist(c[0]) < 1.0e-9 && hi.dist(c[2]) < 1.0e-9)
  assert_eq(whole.edges.length(), 4)
  has_area(whole, @tess.measure(saddle).area, 1.0e-9)
}

///|
test "in_place_untrims_a_surface" {
  let b = drilled_plate()
  let top = p3(5.0, 5.0, 2.0)
  let sheet = copied_faces(b, [top, p3(5.0, 5.0, 0.0)])
  assert_eq((sheet.faces.length(), holes_in(sheet)), (2, 6))
  let whole = untrimmed(sheet, top, in_place=true)
  assert_eq((whole.faces.length(), holes_in(whole)), (2, 3))
  has_area(whole, 1600.0 - 12.0 * PI, 1.0e-9)
}

///|
test "a_quarter_cylinder_untrims_to_the_full_cylinder" {
  let sheet = arc_sheet(PI / 2.0, 20.0)
  let on = p3(10.0 * 0.5.sqrt(), 10.0 * 0.5.sqrt(), 10.0)
  has_area(untrimmed(sheet, on, outer=Span, in_place=true), 100.0 * PI, 1.0e-9)
  let full = untrimmed(sheet, on, outer=Full, in_place=true)
  assert_eq(one_face(full, on).length(), full.faces.length())
  has_area(full, 400.0 * PI, 1.0e-9)
  let (lo, hi) = corners(full)
  assert_true(lo.z.abs() < 1.0e-9 && (hi.z - 20.0).abs() < 1.0e-9)
}

///|
test "a_cone_piece_untrims_to_its_full_frustum" {
  let (s, c) = @det.sin_cos(0.5)
  let full = untrimmed(cone_piece(), p3(7.5 * c, 7.5 * s, -5.0), outer=Full)
  has_area(full, PI * 15.0 * 125.0.sqrt(), 1.0e-9)
  let (lo, hi) = corners(full)
  assert_true((lo.z + 10.0).abs() < 1.0e-6 && hi.z.abs() < 1.0e-6)
}

///|
test "a_sphere_piece_untrims_to_the_whole_sphere" {
  let on = p3(0.0, 10.0, 0.0)
  let half = round_piece(0.0, 10.0, -PI / 2.0, PI, PI)
  has_area(half, 200.0 * PI, 1.0e-6)
  let piece = cut_by(half, p3(0.0, 0.0, 5.0), p3(0.0, 0.0, 1.0), on)
  assert_true(@tess.measure(piece).area < 200.0 * PI)
  has_area(untrimmed(piece, on, outer=Full), 400.0 * PI, 1.0e-6)
}

///|
test "a_torus_piece_untrims_to_the_whole_torus" {
  let on = p3(0.0, 13.0, 0.0)
  let half = round_piece(10.0, 3.0, -2.5, 5.0, PI)
  let piece = cut_by(half, p3(0.0, 0.0, 1.0), p3(0.0, 0.0, 1.0), on)
  has_area(untrimmed(piece, on, outer=Full), 120.0 * PI * PI, 1.0e-6)
}

///|
test "a_planes_full_boundary_is_its_span" {
  let full = untrimmed(drilled_plate(), p3(5.0, 5.0, 2.0), outer=Full)
  has_area(full, 800.0, 1.0e-9)
}

///|
test "hostile_inputs_are_refused" {
  let b = drilled_plate()
  let why = holes => {
    refusal(() => @surfaces.untrim(b, [0], Some(holes), Kept, false, 50.0))
  }
  assert_eq(
    why([p3(@double.not_a_number, 0.0, 0.0)]),
    "a hole point is not finite",
  )
  assert_eq(
    why(Array::make(10_001, p3(0.0, 0.0, 0.0))),
    "too many holes picked",
  )
}
