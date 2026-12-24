// Lone blends wider than a face beside their edge, past or up to that face's far edge. The
// shapes, the counts and the closed forms are those of
// solidcore-ops/tests/blend_room.rs (a_round_wider_than_a_low_step…, a_chamfer_wider_than_a_low
// _step…, …_stops_at_a_notch, what_stands_on_a_low_step…) and of crates/engine/src/cmd/
// features.rs (a_new_fillet_keeps_the_edge_past_a_short_face…) and tests.rs
// (a_chamfer_wider_than_its_step…); the calls are this package's.

///|
fn poly(
  points : Array[(Double, Double)],
  h : Double,
) -> @brep.Brep raise DressError {
  let n = points.length()
  drawn(
    Array::makei(n, i => {
      let a = points[i]
      let b = points[(i + 1) % n]
      Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
    }),
    h,
  )
}

///|
/// A step `h` high, 20 long along z.
fn low_step(h : Double) -> @brep.Brep raise DressError {
  poly(
    [
      (0.0, 0.0),
      (20.0, 0.0),
      (20.0, 10.0),
      (10.0, 10.0),
      (10.0, 10.0 + h),
      (0.0, 10.0 + h),
    ],
    20.0,
  )
}

///|
/// The area under a circle of radius `r` about its centre, from there to `u`.
fn under_arc(r : Double, u : Double) -> Double {
  0.5 * (u * (r * r - u * u).sqrt() + r * r * @det.asin(u / r))
}

///|
fn step_round_taken(r : Double, h : Double, keep : Bool) -> Double {
  let s = (r * r - (r - h) * (r - h)).sqrt()
  let corner = r * s - under_arc(r, s)
  if keep {
    corner
  } else {
    corner + (r - s) * h
  }
}

///|
test "a round wider than a low step keeps its foot or rolls past it" {
  for c in [(0.2, 1.0), (0.5, 2.0), (1.0, 1.5)] {
    let (h, r) = c
    let b = low_step(h)
    let before = 20.0 * (200.0 + 10.0 * h)
    for keep in [true, false] {
      let made = fillet(
        b,
        at_points([(10.0, 10.0 + h, 10.0)]),
        r,
        keep_edges=keep,
      )
      sized(
        "step \{h} \{r} \{keep}",
        made.body,
        before - 20.0 * step_round_taken(r, h, keep),
        (8, 18, 12),
        within=1.0e-9,
      )
    }
  }
}

///|
test "a chamfer wider than a low step keeps its foot or cuts into the floor" {
  for c in [(0.2, 1.0), (0.5, 2.0)] {
    let (h, d) = c
    let b = low_step(h)
    let before = 20.0 * (200.0 + 10.0 * h)
    for keep in [true, false] {
      let made = chamfer(
        b,
        at_points([(10.0, 10.0 + h, 10.0)]),
        d,
        keep_edges=keep,
      )
      let (counts, taken) = if keep {
        ((8, 18, 12), 0.5 * d * h)
      } else {
        ((9, 21, 14), 0.5 * d * d)
      }
      sized(
        "step \{h} \{d} \{keep}",
        made.body,
        before - 20.0 * taken,
        counts,
        within=1.0e-9,
      )
    }
  }
}

///|
test "a round past a plate's far edge, kept or rolled past" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 10.0)).brep
  let r = 15.0
  let xc = (r * r - 25.0).sqrt()
  let xm = r - xc
  let keep = 12000.0 - 40.0 * (r * xc - under_arc(r, xc))
  let roll = 12000.0 - 40.0 * (10.0 * xm + r * (r - xm) - under_arc(r, r - xm))
  for c in [(true, keep), (false, roll)] {
    let made = fillet(b, at_points([(20.0, 0.0, 10.0)]), r, keep_edges=c.0)
    sized("plate \{c.0}", made.body, c.1, (6, 12, 8), within=1.0e-9)
  }
}

///|
/// What stands on the step within the blend, or a notch across its edge: built right or not
/// at all.
test "a low step with something on it" {
  let b = low_step(0.5)
  let pin = @primitives.make_box(v3(8.75, 10.25, 9.0), v3(0.5, 2.0, 2.0)).brep
  let made = @boolean.boolean(b, pin, Union)
  guard made.body is Some(standing) else { fail("no pin") }
  let notch = @primitives.make_box(v3(9.5, 9.5, 8.0), v3(1.0, 1.0, 4.0)).brep
  let notched = less(b, notch)
  for keep in [true, false] {
    // the app's numbers
    let made = fillet(
        standing,
        at_points([(10.0, 10.5, 4.0)]),
        2.0,
        keep_edges=keep,
      ).body
    let (v, a) = if keep {
      (4097.61914643, 1630.97128992)
    } else {
      (4091.09227139, 1631.39097934)
    }
    measures("a round", made, v, a, 1.0e-9)
    refused_too_large(() => {
      chamfer(standing, at_points([(10.0, 10.5, 4.0)]), 2.0, keep_edges=keep)
    })
    refused_too_large(() => {
      chamfer(notched, at_points([(10.0, 10.5, 4.0)]), 1.0, keep_edges=keep)
    })
  }
}
