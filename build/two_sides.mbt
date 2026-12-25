// Extrudes tapered on both sides of the sketch: each side leans on its own from the plane the
// extrude starts on, and the two become one tool for each profile. Ported from the two-sided part
// of `feature_tools_with_constructor` of `crates/doc/src/eval.rs`.

///|
/// The two sides of an extrude, `a` where the second one ends and `b` the first, both measured
/// from the plane `off` over the sketch.
fn tapered_sides(
  extent : Extent,
  a : Double,
  b : Double,
  off : Double,
  taper : Double,
  taper2 : Double,
) -> Interval raise Failure {
  if a == 0.0 && b == 0.0 {
    raise Invalid("extrude distance is zero")
  }
  if a * b > 0.0 {
    raise Invalid(
      "not supported yet: a taper on two sides whose ends lie on one side of the start",
    )
  }
  let (lo, hi) = if a <= b { (off + a, off + b) } else { (off + b, off + a) }
  within_reach([lo, hi])
  let whole = Interval::new(
    lo,
    hi,
    if extent.distance2 is Some(_) {
      TwoSided
    } else {
      ByHeight
    },
    one_sided?=if extent.distance2 is None { extent.one_sided } else { None },
  )
  let lean = (reach : Double, taper : Double) => {
    if taper == 0.0 {
      None
    } else {
      let slope = @det.tan(taper)
      Some({
        from: off,
        slope: if reach > 0.0 {
          slope
        } else {
          -slope
        },
        corners: extent.corners,
      })
    }
  }
  // Leaning alike, or with one side only, it is one piece.
  if (a != 0.0 && b != 0.0 && (taper + taper2).abs() <= 1.0e-12) || a == 0.0 {
    return { ..whole, lean: lean(b, taper), }
  }
  if b == 0.0 {
    return { ..whole, lean: lean(a, taper2), }
  }
  let side = (reach : Double, taper : Double) => {
    // The plane it starts on lies inside the tool and has no name.
    let lean = lean(reach, taper)
    if reach > 0.0 {
      {
        ..whole,
        lo: off,
        caps: ("", whole.caps.1),
        cap_synonyms: ([], whole.cap_synonyms.1),
        lean,
      }
    } else {
      {
        ..whole,
        hi: off,
        caps: (whole.caps.0, ""),
        cap_synonyms: (whole.cap_synonyms.0, []),
        lean,
      }
    }
  }
  { ..side(b, taper), beside: Some(side(a, taper2)), }
}

///|
/// What tells an interval from others in a key.
fn Interval::key(self : Interval) -> String {
  let lean = match self.lean {
    Some(l) => ":\{bits(l.from)}:\{bits(l.slope)}:\{corner_key(l.corners)}"
    None => ""
  }
  let own = "\{bits(self.lo)}:\{bits(self.hi)}:\{self.caps.0}:\{self.caps.1}\{lean}"
  match self.beside {
    Some(other) => "\{own}&\{other.key()}"
    None => own
  }
}

///|
/// Whether the second side goes into the union first: pieces named alike are numbered along the
/// spread of the two ends.
fn Interval::sides_swapped(self : Interval, normal : @values.Vec3) -> Bool {
  let far = (i : Interval) => {
    normal.scale(if i.caps.0 == "" { i.hi } else { i.lo })
  }
  self.beside is Some(other) &&
  along_spread([(0, far(self)), (1, far(other))]) is [1, ..]
}

///|
/// One tool for each region, of the two that `tools` holds one after the other where `pairs`
/// says what becomes of them.
fn Run::paired(
  self : Run,
  f : Feature,
  key : String,
  tools : Array[Tool],
  pairs : Array[BooleanKind?],
  swapped : Bool,
) -> Array[Operand] raise Failure {
  let operands = []
  let mut at = 0
  for k, pair in pairs {
    let key = "\{key}|tool|\{k}"
    guard tools.get(at) is Some(first) else { break }
    at += 1
    guard pair is Some(kind) else {
      operands.push({
        brep: first.brep,
        names: made_names(first.roles, f.id),
        key,
        trace: None,
      })
      continue
    }
    guard tools.get(at) is Some(second) else { break }
    at += 1
    let (first, second) = if swapped {
      (second, first)
    } else {
      (first, second)
    }
    let shape = self.one(key, () => {
      guard boolean_brep(first.brep, second.brep, kind) is Some((brep, origins)) else {
        raise Invalid("the taper closes the thin wall")
      }
      // Faces named alike stay so: the body they go into tells them apart by what is round
      // them there.
      let own = [made_names(first.roles, f.id), made_names(second.roles, f.id)]
      let names = origins.mapi((i, from) => {
        let from = from.copy()
        from.sort()
        let names : Array[FaceName] = []
        for origin in from {
          if own.get(origin.0) is Some(of) &&
            of.get(origin.1) is Some(n) &&
            !names.any(m => m.name == n.name) {
            names.push(n)
          }
        }
        merged(names).unwrap_or(FaceName::unverified("F\{f.id}:face:\{i}"))
      })
      Shape::new(Some(brep), names)
    })
    guard shape.brep is Some(brep) else {
      raise NotCovered("an extrude like this")
    }
    operands.push({ brep, names: shape.faces, key, trace: None, })
  }
  operands
}

///|
fn corner_key(rule : @extrude.CornerRule) -> String {
  match rule {
    PreserveCurvature => "c"
    Tangent => "t"
    Round => "r"
  }
}
