// Sweeps: whatever is built is one valid shell, or says that it comes apart, whose volume, with
// K 0.5, is that of its flat, and what isn't is said to be not covered. New in this port.

///|
priv struct Tally {
  mut made : Int32
  refused : Map[String, Int32]
}

///|
/// Builds and checks one part, folded and laid flat.
fn Tally::take(
  self : Tally,
  tag : String,
  f : () -> @sheetmetal.Made raise @sheetmetal.SheetError,
) -> @sheetmetal.Made? raise {
  let count = (e : @sheetmetal.SheetError) => {
    guard e is NotCovered(why) else { fail("\{tag}: \{e}") }
    self.refused[why] = self.refused.get(why).unwrap_or(0) + 1
  }
  let m = f() catch {
    e => {
      count(e)
      return None
    }
  }
  let of = (m : @sheetmetal.Made) => {
    if m.notes.any(note => note.has_prefix("the sheet comes apart into ")) {
      m.body.validate_built()
      @tess.measure(m.body).volume
    } else {
      volume_of(m)
    }
  }
  let folded = of(m)
  self.made += 1
  let flat = m.sheet.unfold(feature="U") catch {
    e => {
      count(e)
      return Some(m)
    }
  }
  let flat = of(flat)
  if (folded - flat).abs() > 1.0e-9 * flat {
    fail("\{tag}: \{folded} folded, \{flat} flat")
  }
  Some(m)
}

///|
fn Tally::said(self : Tally) -> String {
  let out = ["made \{self.made}"]
  for why, n in self.refused {
    out.push("\{n} \{why}")
  }
  out.join("\n")
}

///|
fn rad(degrees : Double) -> Double {
  degrees * 3.141592653589793 / 180.0
}

///|
fn tray() -> @sheetmetal.Made raise @sheetmetal.SheetError {
  plate(rule(2.0, 1.5, k=0.5, gap=0.5), rect(0.0, 0.0, 80.0, 50.0))
}

///|
fn sides(z : Double, n : Int32) -> Array[@sheetmetal.FlangeEdge] {
  [
    edge(40.0, 0.0, z),
    edge(80.0, 25.0, z),
    edge(40.0, 50.0, z),
    edge(0.0, 25.0, z),
  ][:n].to_owned()
}

///|
test "flanges round a plate, by angle, position and corner relief" {
  let tally = { made: 0, refused: Map([]), }
  for relief in [@sheetmetal.CornerRelief::Notch, Rectangular, Round] {
    let r = {
      ..rule(2.0, 1.5, k=0.5, gap=0.5),
      corner_relief: relief,
      corner_relief_size: 6.0,
    }
    let m = plate(r, rect(0.0, 0.0, 80.0, 50.0))
    for angle in [30.0, 90.0, 120.0] {
      for position in [@sheetmetal.Position::Inside, Outside, Tangent] {
        for edges in [sides(2.0, 4), sides(0.0, 2)] {
          ignore(
            tally.take("\{angle} \{edges.length()}", () => {
              m.sheet.flange(
                edges,
                height=16.0,
                angle=rad(angle),
                position~,
                feature="F3",
              )
            }),
          )
        }
      }
    }
  }
  @debug.debug_inspect(
    tally.said(),
    content=(
      #|"made 54"
    ),
  )
}

///|
test "flanges set back, run on, offset and flipped" {
  let tally = { made: 0, refused: Map([]), }
  let m = tray()
  for n in 1..<=3 {
    for angle in [45.0, 90.0] {
      for offset in [-3.0, 0.0] {
        for setback in [(0.0, 0.0), (5.0, 0.0), (0.5, 8.0), (3.0, 3.0)] {
          for extension in [(0.0, 0.0), (0.0, 6.0)] {
            for flip in [false, true] {
              ignore(
                tally.take("\{n} \{angle} \{offset} \{flip}", () => {
                  m.sheet.flange(
                    sides(2.0, n),
                    height=16.0,
                    angle=rad(angle),
                    offset~,
                    setback~,
                    extension~,
                    flip~,
                    feature="F3",
                  )
                }),
              )
            }
          }
        }
      }
    }
  }
  @debug.debug_inspect(
    tally.said(),
    content=(
      #|"made 192"
    ),
  )
}

///|
// SolidCraft 0.70.0 builds the same 192 bodies: volume, area and counts.
test "returns and hems on the walls of a tray" {
  let tally = { made: 0, refused: Map([]), }
  let m = tray()
  for angle in [60.0, 90.0, 120.0] {
    for n in 1..<=4 {
      let walls = m.sheet.flange(
        sides(2.0, n),
        height=16.0,
        angle=rad(angle),
        feature="F3",
      )
      let tag = "\{n} walls at \{angle}"
      for side in ["top", "bottom"] {
        // the middles of the walls' far edges on one side
        let tips = []
        for e in walls.body.edges {
          let on = (role : String) => {
            e.uses.any(u => {
              walls.names[u.face].unwrap_or("").has_prefix("F3:" + role)
            })
          }
          if on("far") && on(side) {
            let a = walls.body.vertices[e.vertices.0].point
            let b = walls.body.vertices[e.vertices.1].point
            tips.push((a + b).scale(0.5))
          }
        }
        assert_eq(tips.length(), n)
        for picks in [tips, tips[:1].to_owned()] {
          for a in [45.0, 90.0, 135.0] {
            ignore(
              tally.take("\{tag}, \{picks.length()} returns at \{a}", () => {
                walls.sheet.flange(
                  picks.map(p => @sheetmetal.FlangeEdge::at(p)),
                  height=9.0,
                  angle=rad(a),
                  feature="F4",
                )
              }),
            )
          }
          ignore(
            tally.take("\{tag}, \{picks.length()} hems", () => {
              walls.sheet.hem(picks, length=6.0, gap=0.5, feature="F4")
            }),
          )
        }
      }
    }
  }
  @debug.debug_inspect(
    tally.said(),
    content=(
      #|"made 192"
    ),
  )
}

///|
test "flanges and hems on the ends of contour flanges" {
  let tally = { made: 0, refused: Map([]), }
  let r = rule(2.0, 1.5, k=0.5, gap=0.5)
  for
    points in [
      [v(0.0, 0.0), v(30.0, 0.0), v(30.0, 25.0)],
      [v(0.0, 25.0), v(0.0, 0.0), v(30.0, 0.0), v(30.0, 25.0)],
      [v(0.0, 25.0), v(0.0, 0.0), v(30.0, 0.0), v(30.0, -25.0), v(50.0, -40.0)],
    ] {
    for flip in [false, true] {
      let tag = "\{points.length()} points, \{flip}"
      let c = tally.take(tag, () => {
        @sheetmetal.contour(
          r,
          @values.plane_xy,
          profile(points),
          distance=40.0,
          radius=4.0,
          flip~,
          feature="F2",
          keys=["l1", "l2", "l3", "l4"],
        )
      })
      guard c is Some(c) else { fail(tag) }
      for z in [0.0, 40.0] {
        let picks = []
        for k in 1..<points.length() {
          let m = (points[k - 1] + points[k]).scale(0.5)
          picks.push(edge(m.x, m.y, z))
        }
        for flip in [false, true] {
          ignore(
            tally.take("\{tag}, all flanged at \{z}", () => {
              c.sheet.flange(picks, height=9.0, flip~, feature="F3")
            }),
          )
          for p in picks {
            ignore(
              tally.take("\{tag}, one hem at \{z}", () => {
                c.sheet.hem([p.at], length=7.0, gap=1.0, flip~, feature="F3")
              }),
            )
          }
        }
      }
    }
  }
  @debug.debug_inspect(
    tally.said(),
    content=(
      #|"made 102"
    ),
  )
}

///|
/// `hems_at_a_corner_whose_metal_cant_meet_keep_their_square_ends` of the app's own tests.
test "hems on the edges of a panel" {
  let pi = 3.141592653589793
  let t = 0.7
  let m = plate(rule(t, 0.7, k=0.5), rect(0.0, 0.0, 400.0, 300.0))
  let (left, top) = (p3(0.0, 150.0, t), p3(200.0, 300.0, t))
  let per = (gap : Double) => {
    let r = gap / 2.0
    pi / 2.0 * ((r + t) * (r + t) - r * r) + (12.0 - r - t) * t
  }
  let one = m.sheet.hem([left], length=12.0, gap=1.2, feature="F3")
  for x in [(true, 1.2), (false, 3.0)] {
    let (flip, gap) = x
    let two = one.sheet.hem([top], length=12.0, gap~, flip~, feature="F4")
    let want = 400.0 * 300.0 * t + 300.0 * per(1.2) + 400.0 * per(gap)
    assert_true((volume_of(two) - want).abs() < 1.0e-9 * want)
  }
}

///|
/// `hems_on_edges_that_meet_at_a_corner_build_mitred_at_the_corner` of the app's own tests.
test "hems that meet at a corner are mitred there" {
  let t = 0.7
  let m = plate(rule(t, 0.7, k=0.5), rect(0.0, 0.0, 400.0, 300.0))
  let (left, top, right, bottom) = (
    p3(0.0, 150.0, t),
    p3(200.0, 300.0, t),
    p3(400.0, 150.0, t),
    p3(200.0, 0.0, t),
  )
  let cases = [
    [([left, top], 12.0, 1.2)],
    [([left], 12.0, 1.2), ([top], 12.0, 1.2)],
    [([left, top, right], 12.0, 1.2)],
    [([left, top, right, bottom], 12.0, 1.2)],
    [([left], 12.0, 1.2), ([top], 12.0, 1.4)],
    [([left], 12.0, 1.2), ([top], 12.0, 1.6)],
    [([left], 12.0, 1.2), ([top], 20.0, 1.2)],
  ]
  for hems in cases {
    let mut made = m
    for i, h in hems {
      made = made.sheet.hem(h.0, length=h.1, gap=h.2, feature="F\{i + 3}")
    }
    assert_eq(made.body.shells.length(), 1)
    // K is a half: the folded sheet holds what its flat does
    let folded = volume_of(made)
    let flat = made.sheet.unfold(feature="F8")
    assert_true((volume_of(flat) - folded).abs() < 1.0e-9 * folded)
    let again = flat.sheet.refold(feature="F9")
    assert_true((volume_of(again) - folded).abs() < 1.0e-9 * folded)
  }
}
