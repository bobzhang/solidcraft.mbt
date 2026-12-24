///|
/// The groove of an M10 thread cut into a shaft of radius 5 and height `tall`.
fn groove_of_m10(
  tall : Double,
  ends : (GrooveEnd, GrooveEnd),
  from : Double,
  to : Double,
  left~ : Bool = false,
  starts~ : Int32 = 1,
  joined~ : Bool = true,
) -> (Dressed, GrooveSpec) raise {
  let shaft = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      5.0,
      tall,
    ).brep
  let wall = shaft.faces.search_by(f => f.surface is Cylinder(..)).unwrap()
  let h = 1.5 * 3.0.sqrt() / 2.0
  let spec : GrooveSpec = {
    origin: v3(0.0, 0.0, 0.0),
    axis: v3(0.0, 0.0, 1.0),
    across: v3(0.0, 1.0, 0.0),
    left,
    lead: 1.5 * starts.to_double(),
    starts,
    from,
    to,
    crest: 5.0,
    crest_half: 0.5 * 1.5 * 7.0 / 8.0,
    root: 5.0 - 5.0 * h / 8.0,
    root_half: 0.5 * 1.5 / 4.0,
    internal: false,
    ends,
    joined,
  }
  (cut_groove(shaft, wall, spec), spec)
}

///|
/// The mean of the square of the radius over a pitch, by a groove's half widths and radii.
fn mean_square(s : GrooveSpec) -> Double {
  let (a, b) = (s.crest, s.root)
  let pitch = s.lead / s.starts.to_double()
  (
    (pitch - 2.0 * s.crest_half) * a * a +
    2.0 * s.root_half * b * b +
    2.0 * (s.crest_half - s.root_half) * (a * a + a * b + b * b) / 3.0
  ) /
  pitch
}

///|
/// What one turn of a groove takes: its section times the way of its middle (Pappus).
fn turn_volume(s : GrooveSpec) -> Double {
  let depth = s.crest - s.root
  let wide = s.crest_half - s.root_half
  // width(r) = 2 (root_half + wide * (r - root) / depth)
  let flat = s.root_half * (s.crest * s.crest - s.root * s.root)
  let slant = 2.0 * wide * ((2.0 * s.crest + s.root) / 6.0) * depth
  @values.TAU * (flat + slant)
}

///|
/// The walls are rational pieces between stations on the true screw, as the original's: they
/// climb evenly only at those, which is worth 2e-7 of the volume at a lead of 3 mm.
fn close_to(got : Double, want : Double) -> Unit raise {
  guard (got - want).abs() <= 1.0e-6 * want else {
    raise Failure("\{got} for \{want}")
  }
}

///|
test "a groove right through: every cross-section is the same, turned" {
  for tall in [2.0, 7.3, 20.0] {
    for left in [false, true] {
      for starts in [1, 2, 3] {
        let (made, spec) = groove_of_m10(
          tall,
          (Through(0.0), Through(0.0)),
          -1.5 * starts.to_double(),
          tall + 1.5 * starts.to_double(),
          left~,
          starts~,
        )
        let (v, _) = measure(made.body)
        close_to(v, 0.5 * @values.TAU * tall * mean_square(spec))
        made.body.validate_built()
      }
    }
  }
}

///|
test "a groove that stops at both ends" {
  for joined in [false, true] {
    for to in [11.0, 12.5, 13.1] {
      let (made, spec) = groove_of_m10(20.0, (Stops, Stops), 5.0, to, joined~)
      let (v, _) = measure(made.body)
      close_to(
        v,
        0.5 * @values.TAU * 500.0 - (to - 5.0) / 1.5 * turn_volume(spec),
      )
      made.body.validate_built()
    }
  }
}
