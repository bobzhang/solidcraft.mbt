// New in this port: rounds and chamfers along chains of edges that run on into each other,
// against the body SolidCraft made and against volumes worked out by hand.

///|
/// The middle of a use, by its edge.
fn use_middle(d : Draft, q : DUse) -> @values.Vec3 raise DressError {
  at(d.edges, q.edge).middle()
}

///|
/// The body with its faces and loop starts taken where `want` has them, paired by position:
/// for bodies whose order this port doesn't reproduce. Fails where they don't pair up.
fn placed_as(made : Dressed, want : @brep.Brep) -> Dressed raise {
  let mine = Draft::of(made.body)
  let theirs = Draft::of(want)
  let order : Array[Int32] = []
  let near = (a : @values.Vec3, b : @values.Vec3) => (a - b).len() < 1.0e-6
  for g in theirs.faces {
    let mut found = -1
    for i, f in mine.faces {
      if order.contains(i) || f.loops.length() != g.loops.length() {
        continue
      }
      let turned : Array[Array[DUse]] = []
      for k, l in f.loops {
        let first = use_middle(theirs, g.loops[k][0])
        for p, q in l {
          if turned.length() == k && near(use_middle(mine, q), first) {
            turned.push(rotated(l, p))
          }
        }
      }
      if turned.length() == f.loops.length() &&
        turned[0].length() == g.loops[0].length() &&
        near(use_middle(mine, turned[0][1]), use_middle(theirs, g.loops[0][1])) {
        found = i
        mine.faces[i] = { ..f, loops: turned, }
        break
      }
    }
    guard found >= 0 else { fail("a face without its like") }
    order.push(found)
  }
  mine.reordered(order).finish()
}

///|
test "chain" {
  matches("v4top", f_v4top_out, tolerances=1.0e-9, () => {
    let b = record(f_v4top_in) catch { _ => raise Broken("fixture") }
    let made = fillet(b, at_points([top[0]]), 2.0, tangent_chain=true)
    placed_as(made, record(f_v4top_out)) catch {
      e => raise Broken(e.to_string())
    }
  })
}

///|
fn bare() -> @brep.Brep raise DressError {
  record(f_v4_in) catch {
    _ => raise Broken("fixture")
  }
}

///|
fn rounded(
  b : @brep.Brep,
  points : Array[(Double, Double, Double)],
  r : Double,
) -> @brep.Brep raise DressError {
  fillet(b, at_points(points), r, tangent_chain=true).body
}

///|
fn cut_flat(
  b : @brep.Brep,
  points : Array[(Double, Double, Double)],
  a : Double,
  side~ : ChamferSide = Equal,
) -> @brep.Brep raise DressError {
  chamfer(b, at_points(points), a, side~, tangent_chain=true).body
}

///|
fn drawn(segs : Array[@values.Seg2], h : Double) -> @brep.Brep raise DressError {
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  @extrude.extrude_region(flat_xy, region, 0.0, h).brep catch {
    _ => raise Broken("drawn")
  }
}

///|
/// A slot `long` between its ends' centres.
fn slot(long : Double, r : Double) -> Array[@values.Seg2] {
  [
    Line(a=v2(0.0, -r), b=v2(long, -r)),
    Arc(center=v2(long, 0.0), radius=r, start=-PI / 2.0, sweep=PI),
    Line(a=v2(long, r), b=v2(0.0, r)),
    Arc(center=v2(0.0, 0.0), radius=r, start=PI / 2.0, sweep=PI),
  ]
}

///|
fn less(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise DressError {
  let made = @boolean.boolean(a, b, Difference) catch {
    _ => raise Broken("operand")
  }
  guard made.body is Some(made) else { raise Broken("nothing left") }
  made
}

///|
fn same_size(name : String, a : @brep.Brep, b : @brep.Brep) -> Unit raise {
  let (v, s) = measure(a)
  let (w, t) = measure(b)
  guard close(v, w, 1.0e-12) && close(s, t, 1.0e-12) else {
    fail("\{name}: \{v} \{s}, want \{w} \{t}")
  }
}

///|
/// The body's volume, and its faces, edges and vertices.
fn sized(
  name : String,
  b : @brep.Brep,
  volume : Double,
  counts : (Int32, Int32, Int32),
  within~ : Double = 1.0e-12,
) -> Unit raise {
  let (v, _) = measure(b)
  guard close(v, volume, within) else {
    fail("\{name}: volume \{v}, want \{volume}")
  }
  let raw = (b.faces.length(), b.edges.length(), b.vertices.length())
  guard raw == counts else { fail("\{name}: \{raw.0} \{raw.1} \{raw.2}") }
}

///|
/// What rounding an edge of length `l` square takes away.
fn off_line(r : Double, l : Double) -> Double {
  (1.0 - PI / 4.0) * r * r * l
}

///|
/// What rounding `angle` of the rim of a cylinder of radius `big` takes away, or with a negative
/// `r` that of a hole or the fill at a pocket's foot.
fn off_arc(r : Double, big : Double, angle : Double) -> Double {
  // the square's and the quarter disc's areas times the lengths their centroids run
  angle *
  (
    r * r * (big - r / 2.0) -
    PI / 4.0 * r * r * (big - r + 4.0 * r / (3.0 * PI))
  )
}

///|
fn bevel(a : Double, b : Double, l : Double) -> Double {
  0.5 * a * b * l
}

///|
/// `inward` along the flat face, `down` along the wall.
fn bevel_arc(
  inward : Double,
  down : Double,
  big : Double,
  angle : Double,
) -> Double {
  angle * 0.5 * inward.abs() * down * (big - inward / 3.0)
}

///|
test "chains round a block" {
  let v4 = rounded(bare(), upright, 3.0)
  let straight = 2.0 * (24.0 + 14.0)
  let whole = 6000.0 - 4.0 * off_line(3.0, 10.0)
  let turn = 2.0 * PI
  let two = off_line(2.0, straight) + off_arc(2.0, 3.0, turn)
  let one = off_line(1.0, straight) + off_arc(1.0, 3.0, turn)
  sized("top", rounded(v4, [top[0]], 2.0), whole - two, (18, 40, 24))
  let both = rounded(v4, [top[0], bottom[2]], 2.0)
  sized("both", both, whole - 2.0 * two, (26, 56, 32))
  same_size("every edge", rounded(v4, [..top, ..bottom], 2.0), both)
  sized(
    "in turn",
    rounded(rounded(v4, [top[0]], 2.0), [bottom[2]], 1.0),
    whole - two - one,
    (26, 56, 32),
  )
  // as large as the arcs it follows: the balls of the rounds made at once
  let balls = rounded(bare(), [..upright, ..top], 3.0)
  let equal = rounded(v4, [top[0]], 3.0)
  same_size("equal", equal, balls)
  assert_eq(equal.faces.length(), balls.faces.length())
  assert_eq(equal.edges.length(), balls.edges.length())
  assert_eq(equal.vertices.length(), balls.vertices.length())
  // larger than the arcs, by the area over the plan of each part (SolidCraft measures
  // B/ask-app/chain-larger to the same 12 digits)
  let past = (r : Double) => {
    let ends = (r - 3.0) * r * r * (5.0 / 6.0 - PI / 4.0)
    whole -
    off_line(r, straight) +
    8.0 * ends -
    4.0 * (3.0 * (r - 3.0) + 9.0 * PI / 4.0) * r / 3.0
  }
  for r in [3.25, 4.0, 8.0] {
    sized("larger", rounded(v4, [top[0]], r), past(r), (18, 36, 20))
  }
  let (v, a) = measure(rounded(v4, [top[0]], 4.0))
  assert_true(close(v, 5614.22409542, 1.0e-12))
  assert_true(close(a, 1961.77059471, 1.0e-11))
  // the same in a pocket, along its floor
  let around = @primitives.make_box(v3(-5.0, -5.0, -5.0), v3(40.0, 30.0, 15.0))
  let hole = less(around.brep, v4)
  let floor = [(15.0, 0.0, 0.0)]
  let (hollow, _) = measure(hole)
  let filled = rounded(hole, floor, 4.0)
  sized(
    "in a pocket",
    filled,
    hollow + whole - past(4.0),
    (filled.faces.length(), filled.edges.length(), filled.vertices.length()),
  )
  assert_eq(filled.faces.length(), hole.faces.length() + 8)
  // an open chain, ending on two walls
  let corner = rounded(bare(), [upright[2]], 8.0)
  sized(
    "open",
    rounded(corner, [top[1]], 4.0),
    6000.0 -
    off_line(8.0, 10.0) -
    off_line(4.0, 34.0) -
    off_arc(4.0, 8.0, PI / 2.0),
    (10, 22, 14),
  )
}

///|
test "chamfers along chains" {
  let v4 = rounded(bare(), upright, 3.0)
  let straight = 2.0 * (24.0 + 14.0)
  let whole = 6000.0 - 4.0 * off_line(3.0, 10.0)
  let turn = 2.0 * PI
  sized(
    "equal",
    cut_flat(v4, [top[0]], 2.0),
    whole - bevel(2.0, 2.0, straight) - bevel_arc(2.0, 2.0, 3.0, turn),
    (18, 40, 24),
  )
  sized(
    "to a point",
    cut_flat(v4, [top[0]], 3.0),
    whole - bevel(3.0, 3.0, straight) - bevel_arc(3.0, 3.0, 3.0, turn),
    (18, 36, 20),
  )
  // the closed form of solidcore-ops/tests/blend.rs, #12127
  for d in [3.25, 4.0, 8.0] {
    let taken = straight * d * d / 2.0 +
      2.0 / 3.0 * PI * 9.0 * d -
      4.0 / 3.0 * d * (d - 3.0) * (d - 6.0)
    sized(
      "past the arcs",
      cut_flat(v4, [top[0]], d),
      whole - taken,
      (18, 36, 20),
    )
  }
  let uneven = cut_flat(v4, [top[0]], 2.0, side=Distance(1.0))
  sized(
    "uneven",
    uneven,
    whole - bevel(2.0, 1.0, straight) - bevel_arc(2.0, 1.0, 3.0, turn),
    (18, 40, 24),
  )
  let on_arc = (30.0 - 0.8786796564403576, 0.8786796564403576, 10.0)
  same_size(
    "uneven from an arc",
    cut_flat(v4, [on_arc], 2.0, side=Distance(1.0)),
    uneven,
  )
  assert_true(
    outcome(() => {
      chamfer(
        v4,
        at_points([top[0]]),
        4.0,
        side=Distance(3.5),
        tangent_chain=true,
      )
    }).has_prefix("not covered"),
  )
}

///|
test "chains round a slot and a pocket" {
  let plate = drawn(slot(20.0, 8.0), 6.0)
  let (whole, _) = measure(plate)
  let turn = 2.0 * PI
  sized(
    "slot",
    rounded(plate, [(10.0, -8.0, 6.0)], 2.0),
    whole - off_line(2.0, 40.0) - off_arc(2.0, 8.0, turn),
    (10, 20, 12),
  )
  let big = @primitives.make_box(v3(-15.0, -15.0, 0.0), v3(50.0, 30.0, 10.0))
  let tool = @primitives.transform(
    { brep: drawn(slot(20.0, 6.0), 6.0), origins: [], },
    @geom.Matrix::translation(v3(0.0, 0.0, 5.0)),
  )
  let pocket = less(big.brep, tool.brep)
  let (whole, _) = measure(pocket)
  let rim = [(10.0, -6.0, 10.0)]
  let floor = [(10.0, -6.0, 5.0)]
  let outward = off_line(2.0, 40.0) + off_arc(-2.0, 6.0, turn)
  sized("rim", rounded(pocket, rim, 2.0), whole - outward, (15, 32, 20))
  let fill = off_line(2.0, 40.0) + off_arc(2.0, 6.0, turn)
  sized("floor", rounded(pocket, floor, 2.0), whole + fill, (15, 32, 20))
  sized(
    "rim cut",
    cut_flat(pocket, rim, 2.0),
    whole - bevel(2.0, 2.0, 40.0) - bevel_arc(-2.0, 2.0, 6.0, turn),
    (15, 32, 20),
  )
  sized(
    "floor cut",
    cut_flat(pocket, floor, 2.0),
    whole + bevel(2.0, 2.0, 40.0) + bevel_arc(2.0, 2.0, 6.0, turn),
    (15, 32, 20),
  )
}

///|
/// A block with upright edges rounded `big`, and `small` round the foot (0: sharp).
fn tub(
  l : Double,
  w : Double,
  h : Double,
  big : Double,
  small : Double,
) -> Double {
  let whole = l * w * h - 4.0 * off_line(big, h)
  if small == 0.0 {
    whole
  } else {
    whole -
    off_line(small, 2.0 * (l + w - 4.0 * big)) -
    off_arc(small, big, 2.0 * PI)
  }
}

///|
test "shells of rounded blocks" {
  let hollow = (
    name : String,
    b : @brep.Brep,
    t : Double,
    side : ShellSide,
    volume : Double,
    counts : (Int32, Int32, Int32),
  ) => {
    let up = v3(15.0, 10.0, 10.0)
    sized(name, shell(b, FacePicks::at([up]), t, side~).body, volume, counts)
  }
  let v4 = rounded(bare(), upright, 3.0)
  let soft = rounded(v4, [bottom[2]], 2.0)
  let balls = rounded(v4, [bottom[2]], 3.0)
  let whole = tub(30.0, 20.0, 10.0, 3.0, 2.0)
  hollow(
    "1",
    soft,
    1.0,
    Inside,
    whole - tub(28.0, 18.0, 9.0, 2.0, 1.0),
    (35, 80, 48),
  )
  hollow(
    "balls",
    balls,
    1.0,
    Inside,
    tub(30.0, 20.0, 10.0, 3.0, 3.0) - tub(28.0, 18.0, 9.0, 2.0, 2.0),
    (35, 72, 40),
  )
  hollow(
    "outside",
    soft,
    1.0,
    Outside,
    tub(32.0, 22.0, 11.0, 4.0, 3.0) - whole,
    (35, 80, 48),
  )
  // walls as thick as the round and thicker: a sharp edge inside
  hollow(
    "2",
    soft,
    2.0,
    Inside,
    whole - tub(26.0, 16.0, 8.0, 1.0, 0.0),
    (27, 64, 40),
  )
  hollow(
    "2.5",
    soft,
    2.5,
    Inside,
    whole - tub(25.0, 15.0, 7.5, 0.5, 0.0),
    (27, 64, 40),
  )
  hollow("3", soft, 3.0, Inside, whole - 24.0 * 14.0 * 7.0, (23, 52, 32))
  hollow("4", soft, 4.0, Inside, whole - 22.0 * 12.0 * 6.0, (23, 52, 32))
  hollow(
    "uprights",
    v4,
    3.0,
    Inside,
    tub(30.0, 20.0, 10.0, 3.0, 0.0) - 24.0 * 14.0 * 7.0,
    (15, 36, 24),
  )
  hollow(
    "balls 3",
    balls,
    3.0,
    Inside,
    tub(30.0, 20.0, 10.0, 3.0, 3.0) - 24.0 * 14.0 * 7.0,
    (23, 48, 28),
  )
  // cones: the floor's leg 2 and 2, inside sqrt 2 both ways
  let bevelled = (l : Double, w : Double, h : Double, big : Double, d : Double) => {
    let run = 2.0 * (l + w - 4.0 * big)
    let turn = 2.0 * PI
    let volume = tub(l, w, h, big, 0.0) -
      bevel(d, d, run) -
      bevel_arc(d, d, big, turn)
    let round = (4.0 - PI) * (big - d) * (big - d)
    let area = (run + turn * big) * (h - d) +
      (l - 2.0 * d) * (w - 2.0 * d) -
      round +
      (run + PI * (2.0 * big - d)) * d * 2.0.sqrt()
    (volume, area)
  }
  let cut = cut_flat(v4, [bottom[2]], 2.0)
  let b = shell(cut, FacePicks::at([v3(15.0, 10.0, 10.0)]), 1.0).body
  let (v, a) = measure(b)
  let (v0, a0) = bevelled(30.0, 20.0, 10.0, 3.0, 2.0)
  let (v1, a1) = bevelled(28.0, 18.0, 9.0, 2.0, 2.0.sqrt())
  let rim = 600.0 - (4.0 - PI) * 9.0 - (504.0 - (4.0 - PI) * 4.0)
  assert_true(close(v, v0 - v1, 1.0e-12))
  assert_true(close(a, a0 + a1 + rim, 1.0e-12))
  sized(
    "closed",
    shell(soft, FacePicks::at([]), 1.0).body,
    whole - tub(28.0, 18.0, 8.0, 2.0, 1.0),
    (36, 80, 48),
  )
  sized(
    "closed 2",
    shell(soft, FacePicks::at([]), 2.0).body,
    whole - tub(26.0, 16.0, 6.0, 1.0, 0.0),
    (28, 64, 40),
  )
}

///|
/// What a blend of size `r` along a flat face's rim takes away, or with a valley's sign fills:
/// its depth at each inset `w` times the length `along(w)` of the rim moved in by `w`.
fn off_level(
  r : Double,
  flat : Bool,
  along : (Double) -> Double,
) -> Double raise DressError {
  let mut v = 0.0
  for k in 0..<4 {
    let step = PI / 8.0
    let from = step * k.to_double()
    gauss(from, from + step, (t, weight) => {
      // w = r (1 - cos t): both depths are smooth in t
      let (c, s) = (@det.cos(t), @det.sin(t))
      let depth = if flat { r * c } else { r * (1.0 - s) }
      v += weight * depth * r * s * along(r * (1.0 - c))
    })
  }
  v
}

///|
/// A block 30 x 20 x 10 with a cylinder of radius 6 about (15, 0) cut out of its side.
fn bitten() -> (@brep.Brep, Double) raise DressError {
  let tool = @primitives.make_cylinder(
    v3(15.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    6.0,
    10.0,
  ) catch {
    _ => raise Broken("tool")
  }
  (less(bare(), tool.brep), 6000.0 - 180.0 * PI)
}

///|
/// The same block with the cylinder joined on.
fn bossed() -> (@brep.Brep, Double) raise DressError {
  let tool = @primitives.make_cylinder(
    v3(15.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    6.0,
    10.0,
  ) catch {
    _ => raise Broken("tool")
  }
  let made = @boolean.boolean(bare(), tool.brep, @boolean.Union) catch {
    _ => raise Broken("union")
  }
  guard made.body is Some(b) else { raise Broken("union") }
  (b, 6000.0 + 180.0 * PI)
}

///|
test "blends of a flat face's rim that end at round and flat walls" {
  // the curves across the ends are fitted cubics; the formulas are exact
  let within = 1.0e-10
  let left = (5.0, 0.0, 10.0)
  let right = (25.0, 0.0, 10.0)
  let wall = (w : Double) => 15.0 - (36.0 - w * w).sqrt()
  let (bite, whole) = bitten()
  let bore = (15.0, 6.0, 10.0)
  // the bore's rim moved in is a circle of radius 6 + w, the side the line y = w
  let line = (w : Double) => 15.0 - ((6.0 + w) * (6.0 + w) - w * w).sqrt()
  let arc = (w : Double) => (6.0 + w) * (PI - 2.0 * @det.asin(w / (6.0 + w)))
  for flat in [false, true] {
    let cut = (b, points) => {
      if flat {
        cut_flat(b, points, 2.0)
      } else {
        rounded(b, points, 2.0)
      }
    }
    let off = along => off_level(2.0, flat, along)
    sized(
      "side to bore",
      cut(bite, [left]),
      whole - off(wall),
      (10, 24, 16),
      within~,
    )
    sized(
      "bore between walls",
      cut(bite, [bore]),
      whole - off(w => PI * (6.0 + w)),
      (11, 26, 17),
      within~,
    )
    sized(
      "bore and sides",
      cut(bite, [left, bore, right]),
      whole - off(w => 2.0 * line(w) + arc(w)),
      (13, 30, 19),
      within~,
    )
    let (bump, full) = bossed()
    let rim = (15.0, -6.0, 10.0)
    sized(
      "side to boss",
      cut(bump, [left]),
      full - off(wall),
      (9, 21, 14),
      within~,
    )
    sized(
      "boss rim",
      cut(bump, [rim]),
      full - off(w => PI * (6.0 - w)),
      (9, 21, 14),
      within~,
    )
    // moved in, the boss's rim is a circle of radius 6 - w that runs on up to y = w
    sized(
      "boss rim and sides",
      cut(bump, [left, rim, right]),
      full -
      off(w => {
        2.0 * (15.0 - ((6.0 - w) * (6.0 - w) - w * w).sqrt()) +
        (6.0 - w) * (PI + 2.0 * @det.asin(w / (6.0 - w)))
      }),
      (11, 25, 16),
      within~,
    )
  }
  sized(
    "whole top",
    rounded(
      bite,
      [
        left,
        bore,
        right,
        (0.0, 10.0, 10.0),
        (30.0, 10.0, 10.0),
        (15.0, 20.0, 10.0),
      ],
      2.0,
    ),
    whole -
    off_level(2.0, false, w => {
      2.0 * (line(w) - w) + arc(w) + 2.0 * (20.0 - 2.0 * w) + 30.0 - 2.0 * w
    }),
    (16, 35, 21),
    within~,
  )
}

///|
/// The app's measurements of its example part `fillet_ending_at_a_slight_bend`.
test "a round that ends at a slight bend is capped" {
  let turn = (p : @values.Vec2, c : @values.Vec2) => {
    @det.atan2(p.y - c.y, p.x - c.x)
  }
  let (a, b, c, d, e) = (
    v2(53.45974871144608, 12.924986178291988),
    v2(160.37924613433825, 38.774958534875964),
    v2(156.61925015519876, 54.32688543275118),
    v2(74.97163394135383, 34.58690654226886),
    v2(35.728226336305426, 41.81499543060756),
  )
  let o = v2(0.0, 0.0)
  let q = v2(63.45664625523915, 82.21468266701174)
  let arm = drawn(
    [
      Line(a~, b~),
      Line(a=b, b=c),
      Line(a=c, b=d),
      Arc(
        center=q,
        radius=49.0,
        start=turn(d, q),
        sweep=turn(e, q) - turn(d, q),
      ),
      Arc(
        center=o,
        radius=55.0,
        start=turn(e, o),
        sweep=2.0 * PI + turn(a, o) - turn(e, o),
      ),
    ],
    16.0,
  )
  let made = rounded(
    arm,
    [
      (54.58082722618695, 34.025266437267746, 16.0),
      (115.7954420482763, 44.45689598751002, 16.0),
    ],
    2.0,
  )
  let (v, s) = measure(made)
  guard close(v, 182025.918461, 1.0e-11) && close(s, 31654.9874526, 1.0e-11) else {
    fail("\{v} \{s}")
  }
  sized("arm", made, v, (10, 22, 14))
}

///|
/// Twice the area of the triangle o, p, q.
fn twice(o : @values.Vec2, p : @values.Vec2, q : @values.Vec2) -> Double {
  ((p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x)).abs()
}

///|
/// The area between a chord `c` of a circle and the circle.
fn segment(big : Double, c : Double) -> Double {
  let a = 2.0 * @det.asin(0.5 * c / big)
  0.5 * big * big * (a - @det.sin(a))
}

///|
fn between(p : @values.Vec2, q : @values.Vec2) -> Double {
  ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)).sqrt()
}

///|
/// The section of a round of radius 1 about `c` with the contacts `p` and `q`, from the edge
/// `e`, without the circles the sides follow.
fn corner_area(
  e : @values.Vec2,
  p : @values.Vec2,
  q : @values.Vec2,
  c : @values.Vec2,
) -> Double {
  0.5 * (twice(e, p, c) + twice(e, q, c)) - @det.asin(0.5 * between(p, q))
}

///|
test "straight edges beside a cylinder that runs along them" {
  // about the cylinder's axis: the edge at (-6, 0), the flat side along y = 0; the ball stands
  // off the cylinder by its radius, on either side of the flat one
  let e = v2(-6.0, 0.0)
  let x = -48.0.sqrt()
  let p = v2(x, 0.0)
  let q = v2(x * 6.0 / 7.0, 6.0 / 7.0)
  let round = corner_area(e, p, q, v2(x, 1.0)) - segment(6.0, between(e, q))
  // a chord of 1 from the edge
  let far = 2.0 * @det.asin(1.0 / 12.0)
  let foot = v2(-6.0 * @det.cos(far), 6.0 * @det.sin(far))
  let flat = 0.5 * twice(e, v2(-7.0, 0.0), foot) - segment(6.0, 1.0)
  let one = [(9.0, 0.0, 6.0)]
  let (bite, whole) = bitten()
  sized("bite", rounded(bite, one, 1.0), whole - 10.0 * round, (10, 24, 16))
  sized(
    "bite flat",
    cut_flat(bite, one, 1.0),
    whole - 10.0 * flat,
    (10, 24, 16),
  )
  let (bump, full) = bossed()
  sized("foot", rounded(bump, one, 1.0), full + 10.0 * round, (9, 21, 14))
  sized("foot flat", cut_flat(bump, one, 1.0), full + 10.0 * flat, (9, 21, 14))
  sized(
    "feet",
    rounded(bump, [..one, (21.0, 0.0, 6.0)], 1.0),
    full + 20.0 * round,
    (10, 24, 16),
  )
  // between two cylinders
  let lens = drawn(
    [
      Arc(
        center=v2(0.0, -6.0),
        radius=10.0,
        start=@det.atan2(6.0, 8.0),
        sweep=PI - 2.0 * @det.atan2(6.0, 8.0),
      ),
      Arc(
        center=v2(0.0, 6.0),
        radius=10.0,
        start=PI + @det.atan2(6.0, 8.0),
        sweep=PI - 2.0 * @det.atan2(6.0, 8.0),
      ),
    ],
    5.0,
  )
  let whole = 10.0 * segment(10.0, 16.0)
  sized("lens", lens, whole, (4, 6, 4))
  let e = v2(8.0, 0.0)
  let c = v2(45.0.sqrt(), 0.0)
  let p = v2(c.x * 10.0 / 9.0, 6.0 / 9.0)
  let q = v2(p.x, -p.y)
  let round = corner_area(e, p, q, c) + 2.0 * segment(10.0, between(e, p))
  let edge = [(8.0, 0.0, 2.5)]
  sized("lens edge", rounded(lens, edge, 1.0), whole - 5.0 * round, (5, 9, 6))
  // each side's chord turns from its tangent by half the arc it spans
  let lean = @det.atan2(8.0, 6.0) - @det.asin(0.05)
  let flat = 0.5 * @det.sin(2.0 * lean) + 2.0 * segment(10.0, 1.0)
  sized("lens flat", cut_flat(lens, edge, 1.0), whole - 5.0 * flat, (5, 9, 6))
}

///|
fn leaning(
  segs : Array[@values.Seg2],
  h : Double,
  degrees : Double,
) -> @brep.Brep raise DressError {
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let slope = @det.sin(degrees * PI / 180.0) / @det.cos(degrees * PI / 180.0)
  let made = @extrude.extrude_tapered(flat_xy, region, 0.0, h, slope) catch {
    _ => raise Broken("leaning")
  }
  guard made is Some(made) else { raise Broken("leaning") }
  made.brep
}

///|
test "blends of a block with leaning sides" {
  let square : Array[@values.Seg2] = [
    Line(a=v2(0.0, 0.0), b=v2(20.0, 0.0)),
    Line(a=v2(20.0, 0.0), b=v2(20.0, 20.0)),
    Line(a=v2(20.0, 20.0), b=v2(0.0, 20.0)),
    Line(a=v2(0.0, 20.0), b=v2(0.0, 0.0)),
  ]
  for degrees in [-5.0, 5.0, -20.0] {
    let block = leaning(square, 10.0, degrees)
    let s = @det.sin(degrees * PI / 180.0) / @det.cos(degrees * PI / 180.0)
    let wide = 20.0 + 20.0 * s
    let whole = (wide * wide * wide - 8000.0) / (6.0 * s)
    sized("block \{degrees}", block, whole, (6, 12, 8))
    // an edge between two sides
    let edge = [(20.0 + 5.0 * s, 20.0 + 5.0 * s, 5.0)]
    let long = 10.0 * (1.0 + 2.0 * s * s).sqrt()
    let turn = @det.acos(s * s / (1.0 + s * s))
    let h = 0.5 * turn
    let area = @det.sin(h) / @det.cos(h) - h
    sized(
      "side edge \{degrees}",
      rounded(block, edge, 1.0),
      whole - area * long,
      (7, 15, 10),
    )
    sized(
      "side edge flat \{degrees}",
      cut_flat(block, edge, 1.0),
      whole - 0.5 * @det.sin(turn) * long,
      (7, 15, 10),
    )
    // an edge of the top, between leaning ends: the area times the length at its centroid
    let top = (10.0, 20.0 + 10.0 * s, 10.0)
    let h = 0.5 * @det.acos(-s / (1.0 + s * s).sqrt())
    let t = @det.sin(h) / @det.cos(h)
    let area = t - h
    // from the round's centre towards the edge
    let moment = t * (@det.cos(h) + 1.0 / @det.cos(h)) / 3.0 -
      2.0 * @det.sin(h) / 3.0
    let deep = area - moment * @det.cos(h)
    sized(
      "top edge \{degrees}",
      rounded(block, [top], 1.0),
      whole - (area * wide - 2.0 * s * deep),
      (7, 15, 10),
    )
    // no ball yet at a corner that isn't square
    let all = [top, (20.0 + 10.0 * s, 10.0, 10.0), ..edge]
    let refused = try {
      ignore(rounded(block, all, 1.0))
      false
    } catch {
      NotCovered(_) => true
      e => raise e
    }
    guard refused else { fail("a corner made that nothing checks") }
  }
}

///|
test "a wall's arc cut from a longer one" {
  for sweep in [0.3, 0.8, 1.3] {
    // 20 along y = 0, round to the left with radius 8, 10 straight on, up to y = 30 and back
    let (co, si) = (@det.cos(sweep), @det.sin(sweep))
    let end = v2(20.0 + 8.0 * si, 8.0 - 8.0 * co)
    let far = v2(end.x + 10.0 * co, end.y + 10.0 * si)
    let plan = drawn(
      [
        Line(a=v2(0.0, 0.0), b=v2(20.0, 0.0)),
        Arc(center=v2(20.0, 8.0), radius=8.0, start=-PI / 2.0, sweep~),
        Line(a=end, b=far),
        Line(a=far, b=v2(far.x, 30.0)),
        Line(a=v2(far.x, 30.0), b=v2(0.0, 30.0)),
        Line(a=v2(0.0, 30.0), b=v2(0.0, 0.0)),
      ],
      14.0,
    )
    let tool = @primitives.make_box(v3(-1.0, -1.0, 2.0), v3(60.0, 60.0, 8.0)) catch {
      _ => raise Broken("tool")
    }
    guard @boolean.boolean(plan, tool.brep, @boolean.Intersection).body
      is Some(cut) else {
      fail("nothing left")
    }
    let uneven = Draft::of(cut).edges
      .iter()
      .any(e => {
        e.nurbs.unwrap_or(e.curve) is RationalSpline(homogeneous=[a, _, c], ..) &&
        (a.w - c.w).abs() > 1.0e-3
      })
    guard uneven else { fail("the arc is even") }
    // the plan's area with every side moved in by `d`
    let tan_half = @det.sin(0.5 * sweep) / @det.cos(0.5 * sweep)
    let corner = 20.0 + 8.0 * tan_half
    let area = (d : Double) => {
      let x = corner + (d * co - d) / si
      let y = (d + (far.x - d - corner) * si) / co
      (far.x - 2.0 * d) * (30.0 - 2.0 * d) -
      0.5 * (far.x - d - x) * (y - d) -
      (8.0 - d) * (8.0 - d) * (tan_half - 0.5 * sweep)
    }
    let (v, _) = measure(cut)
    guard close(v, 8.0 * area(0.0), 1.0e-12) else { fail("block \{v}") }
    let up = FacePicks::at([v3(10.0, 15.0, 10.0)])
    let (v, _) = measure(shell(cut, up, 1.0, side=Inside).body)
    let want = 8.0 * area(0.0) - 7.0 * area(1.0)
    guard close(v, want, 1.0e-12) else { fail("inside \{v}, want \{want}") }
    let (v, _) = measure(shell(cut, up, 1.0, side=Outside).body)
    let want = 9.0 * area(-1.0) - 8.0 * area(0.0)
    guard close(v, want, 1.0e-12) else { fail("outside \{v}, want \{want}") }
  }
}

///|
fn refused_behind(
  name : String,
  make : () -> @brep.Brep raise DressError,
) -> Unit raise {
  let made = try {
    let (v, _) = measure(make())
    Some(v)
  } catch {
    NotCovered("a blend that reaches a hole or a cavity behind its faces") =>
      None
    e => raise e
  }
  guard made is None else {
    fail("\{name}: made a body of \{@debug.to_string(made)}")
  }
}

///|
fn bored(
  b : @brep.Brep,
  at_ : @values.Vec3,
  axis : @values.Vec3,
  r : Double,
  deep : Double,
) -> @brep.Brep raise DressError {
  let tool = @primitives.make_cylinder(at_, axis, r, deep) catch {
    _ => raise Broken("tool")
  }
  less(b, tool.brep)
}

///|
fn cavity(
  b : @brep.Brep,
  corner : @values.Vec3,
  size : @values.Vec3,
) -> @brep.Brep raise DressError {
  let tool = @primitives.make_box(corner, size) catch {
    _ => raise Broken("tool")
  }
  less(b, tool.brep)
}

///|
/// A bore or a cavity that a blend reaches crosses no edge of the faces beside it, and the
/// volume by the blend's own formula is right too.
test "blends that reach something behind their faces" {
  let up = v3(0.0, 0.0, 1.0)
  let edge = [(5.0, 0.0, 10.0)]
  // a blind bore from below, 2 to 4 from the wall, that ends 0.5 under the top: a round comes to
  // it where r - (4 r - 4)^(1/2) = 0.5, at r = 3.914, a chamfer at 2.5
  let b = bored(bare(), v3(15.0, 3.0, -1.0), up, 1.0, 10.5)
  let (before, _) = measure(b)
  for r in [1.0, 2.0, 3.9] {
    sized("bore", rounded(b, edge, r), before - off_line(r, 30.0), (9, 18, 12))
  }
  refused_behind("bore", () => rounded(b, edge, 3.93))
  refused_behind("bore", () => rounded(b, edge, 6.0))
  sized(
    "bore",
    cut_flat(b, edge, 2.45),
    before - 2.45 * 2.45 * 15.0,
    (9, 18, 12),
  )
  refused_behind("bore", () => cut_flat(b, edge, 2.55))
  // the same bore under a ball, under an arc's round and under a rim
  let b = bored(bare(), v3(1.7, 1.7, -1.0), up, 0.25, 10.5)
  let three = [(15.0, 0.0, 10.0), (0.0, 10.0, 10.0), (0.0, 0.0, 5.0)]
  ignore(rounded(b, three, 1.5))
  refused_behind("ball", () => rounded(b, three, 5.0))
  let post = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 10.0, 10.0).brep
  let b = bored(post, v3(7.0, 0.0, -1.0), up, 1.0, 10.5)
  let rim = [(0.0, 10.0, 10.0)]
  ignore(rounded(b, rim, 3.9))
  refused_behind("rim", () => rounded(b, rim, 5.0))
  refused_behind("rim", () => cut_flat(b, rim, 3.0))
  // the fill of a hollow corner that a pin comes near
  let step = cavity(bare(), v3(10.0, -1.0, 4.0), v3(30.0, 30.0, 10.0))
  // from the wall x = 30 of a second step back over the corner, 1 above the floor
  let foot = [(10.0, 10.0, 4.0)]
  let slot = cavity(bare(), v3(10.0, -1.0, 4.0), v3(10.0, 30.0, 10.0))
  let pin = @primitives.make_cylinder(
    v3(25.0, 10.0, 5.0),
    v3(-1.0, 0.0, 0.0),
    0.5,
    14.0,
  )
  guard @boolean.boolean(slot, pin.brep, @boolean.Union).body is Some(b) else {
    fail("no union")
  }
  ignore(rounded(b, foot, 1.0))
  refused_behind("pin", () => rounded(b, foot, 4.0))
  ignore(rounded(step, foot, 3.0))
  // a cavity: its shell stays what it was
  let b = cavity(bare(), v3(10.0, 2.0, 5.0), v3(10.0, 10.0, 4.0))
  let whole = 6000.0 - 400.0
  sized("cavity", b, whole, (12, 24, 16))
  // the round comes to the cavity's edge (2, 9) where r - (4 r - 4)^(1/2) = 1, at r = 5
  sized(
    "cavity",
    rounded(b, edge, 4.98),
    whole - off_line(4.98, 30.0),
    (13, 27, 18),
  )
  refused_behind("cavity", () => rounded(b, edge, 5.05))
  let inner = [(15.0, 2.0, 5.0)]
  let made = rounded(b, inner, 1.0)
  sized("cavity's own edge", made, whole + off_line(1.0, 10.0), (13, 27, 18))
  assert_eq(made.shells.length(), 2)
  assert_eq(made.regions.length(), 3)
}

///|
/// The app's numbers for the test designs `reduced-round-over-blind-bore`,
/// `round-into-cavity-floor-round` (its first round) and `round-into-void-reduce`, and for two
/// designs made for this test (`step` and `under`).
test "a round reduced to fit" {
  let fits = (
    name : String,
    b : @brep.Brep,
    pick : @values.Vec3,
    asked : Double,
    size : String,
  ) => {
    let made = fillet_to_fit(b, EdgePicks::at([pick]), asked)
    let said = "the radius is reduced to \{size} mm, the largest that fits these edges"
    guard made.warning == said else { fail("\{name}: \{made.warning}") }
    measure(made.body)
  }
  let agrees = (name : String, got : (Double, Double), app : (Double, Double)) => {
    guard close(got.0, app.0, 1.0e-11) && close(got.1, app.1, 1.0e-11) else {
      fail("\{name}: \{got.0} \{got.1}")
    }
  }
  let root = 2.0.sqrt()
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 20.0)).brep
  let edge = v3(20.0, 0.0, 20.0)
  // a bore of radius 1 along the edge, p from both faces: (r - p) 2^(1/2) + 1 = r, for p = 3
  // at 7.8284
  let bore = p => {
    bored(block, v3(10.0, p, 20.0 - p), v3(1.0, 0.0, 0.0), 1.0, 30.0)
  }
  agrees(
    "bore",
    fits("bore", bore(3.0), edge, 9.0, "7.828"),
    (15379.7409376, 4027.80274092),
  )
  ignore(fits("deeper bore", bore(4.0), edge, 13.0, "11.24"))
  // a cavity with an edge 2 from both faces: (r - 2) 2^(1/2) = r at 6.8284
  let b = cavity(block, v3(30.0, 2.0, 10.0), v3(8.0, 16.0, 8.0))
  ignore(fits("cavity", b, edge, 7.0, "6.828"))
  // a ball of radius 1.5, 3.5 from both: (r - 3.5) 2^(1/2) + 1.5 = r at 8.3284
  let cube = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 40.0, 40.0)).brep
  let ball = @primitives.make_sphere(v3(20.0, 3.5, 36.5), 1.5).brep
  agrees(
    "ball",
    fits("ball", less(cube, ball), v3(20.0, 0.0, 40.0), 10.0, "8.32"),
    (63391.6526661, 9455.72484309),
  )
  // nothing to reduce
  let made = fillet_to_fit(bore(3.0), EdgePicks::at([edge]), 7.0)
  assert_eq(made.warning, "")
  // where the limit is a size tried, 5 for a bore's side at (1 + 5 (2^(1/2) - 1)) / 2^(1/2), the
  // one below
  let near = (1.0 + 5.0 * (root - 1.0)) / root
  agrees(
    "step",
    fits(
      "step",
      bored(block, v3(-1.0, near, 20.0 - near), v3(1.0, 0.0, 0.0), 1.0, 42.0),
      edge,
      6.0,
      "4.999",
    ),
    (15659.8202894, 4148.49486026),
  )
  // a bore from below that ends under the edge
  let plate = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 20.0, 10.0)).brep
  agrees(
    "under",
    fits(
      "under",
      bored(plate, v3(15.0, 3.0, -1.0), v3(0.0, 0.0, 1.0), 1.0, 10.5),
      v3(5.0, 0.0, 10.0),
      6.0,
      "3.914",
    ),
    (5871.52775427, 2202.71802408),
  )
}

///|
/// What a blend of a whole circle of radius `big` takes, the section's sides leaving it at the
/// angles `a` and `b` from straight out (radians, `a` < `b`): in polar
/// coordinates about the corner, each `rho d rho d phi` at its distance from the axis.
fn ring_taken(
  big : Double,
  a : Double,
  b : Double,
  r : Double,
  flat : Bool,
) -> Double raise DressError {
  let half = 0.5 * (b - a)
  let mid = 0.5 * (a + b)
  let deep = r / @det.sin(half)
  let mut v = 0.0
  for k in 0..<8 {
    let step = PI / 8.0
    let from = -PI / 2.0 + step * k.to_double()
    // sin(phi - mid) = sin(half) sin(t), so that the round's edge is smooth in t
    gauss(from, from + step, (t, w) => {
      let s = @det.sin(half) * @det.sin(t)
      let c = (1.0 - s * s).sqrt()
      let phi = mid + @det.asin(s)
      let w = w * @det.sin(half) * @det.cos(t) / c
      // from the corner out to the blend
      let far = if flat {
        r * @det.cos(half) / c
      } else {
        deep * c - r * @det.cos(t)
      }
      v += w * (big * far * far / 2.0 + @det.cos(phi) * far * far * far / 3.0)
    })
  }
  2.0 * PI * v
}

///|
test "rims of cones" {
  let circle = (r : Double) => {
    let l : Array[@values.Seg2] = [
      Arc(center=v2(0.0, 0.0), radius=r, start=0.0, sweep=2.0 * PI),
    ]
    l
  }
  let blended = (
    name : String,
    b : @brep.Brep,
    big : Double,
    z : Double,
    sides : (Double, Double),
    fills : Bool,
    r : Double,
  ) => {
    let (whole, _) = measure(b)
    let (f, e, v) = (b.faces.length(), b.edges.length(), b.vertices.length())
    for flat in [false, true] {
      let taken = ring_taken(big, sides.0, sides.1, r, flat)
      let want = if fills { whole + taken } else { whole - taken }
      let at_ = [(big, 0.0, z)]
      let made = if flat { cut_flat(b, at_, r) } else { rounded(b, at_, r) }
      sized("\{name} \{flat}", made, want, (f + 1, e + 2, v + 1))
    }
  }
  let right = PI / 2.0
  for lean in [-20.0, 5.0, 30.0] {
    let turn = lean * PI / 180.0
    let slope = @det.sin(turn) / @det.cos(turn)
    let cone = leaning(circle(10.0), 8.0, lean)
    let top = 10.0 + 8.0 * slope
    // straight in, and down the side
    blended("top \{lean}", cone, top, 8.0, (PI, 3.0 * right - turn), false, 1.5)
    // up the side, and straight in
    blended("bottom \{lean}", cone, 10.0, 0.0, (right - turn, PI), false, 1.5)
    // standing on a plate: straight out, and up the side
    let plate = @primitives.make_box(
        v3(-30.0, -30.0, -5.0),
        v3(60.0, 60.0, 5.0),
      ).brep
    guard @boolean.boolean(plate, cone, @boolean.Union).body is Some(boss) else {
      fail("no union")
    }
    blended("foot \{lean}", boss, 10.0, 0.0, (0.0, right - turn), true, 1.5)
    // cut out of a block: a hole's rim, straight out and down its side
    let block = @primitives.make_box(
        v3(-30.0, -30.0, -5.0),
        v3(60.0, 60.0, 13.0),
      ).brep
    blended(
      "hole \{lean}",
      less(block, cone),
      top,
      8.0,
      (-right - turn, 0.0),
      false,
      1.5,
    )
  }
  // the rims of a rod's chamfer, on its top and on its side
  let rod = @primitives.make_cylinder(
    v3(0.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    10.0,
    20.0,
  )
  let rod = cut_flat(rod.brep, [(10.0, 0.0, 20.0)], 3.0)
  blended("chamfer's top", rod, 7.0, 20.0, (PI, 1.75 * PI), false, 1.0)
  blended("chamfer's side", rod, 10.0, 17.0, (0.75 * PI, 1.5 * PI), false, 1.0)
  // too large for the chamfer between
  let made = try {
    let (v, _) = measure(rounded(rod, [(10.0, 0.0, 17.0)], 12.0))
    Some(v)
  } catch {
    NotCovered(_) => None
    e => raise e
  }
  guard made is None else { fail("made \{@debug.to_string(made)}") }
}

///|
/// The app's numbers for the test design `reduced-bar-round`, and for `top-round-ridge-reduce`
/// and `top-round-just-under-ridge-reduce`, which SolidCraft 0.69.0 reduced to 9.99 and 9.999.
/// The version ported here reduces neither (its test
/// `a_reduced_top_round_at_half_the_width_saved_by_0_69_0_keeps_its_size`; see
/// `pressed_wbtest.mbt`), so the two sizes are asked for.
test "rounds reduced to the room between them" {
  let bar = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 25.0, 9.9)).brep
  let long = [
    v3(0.0, 12.5, 0.0),
    v3(10.0, 12.5, 0.0),
    v3(0.0, 12.5, 9.9),
    v3(10.0, 12.5, 9.9),
  ]
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 20.0, 15.0)).brep
  let top = [
    v3(15.0, 0.0, 15.0),
    v3(15.0, 20.0, 15.0),
    v3(0.0, 10.0, 15.0),
    v3(30.0, 10.0, 15.0),
  ]
  let less = (size : String) => {
    "the radius is reduced to \{size} mm, the largest that fits these edges"
  }
  for
    c in [
      (bar, long, 6.0, less("4.95"), 1949.17184986, 938.477929753),
      (block, top, 9.99, "", 7240.60359016, 2214.7016865),
      (block, top, 9.999, "", 7237.77714277, 2214.21331674),
    ] {
    let (b, points, size, said, volume, area) = c
    let made = fillet_to_fit(b, EdgePicks::at(points), size)
    assert_eq(made.warning, said)
    let (v, a) = measure(made.body)
    guard close(v, volume, 1.0e-11) && close(a, area, 1.0e-7) else {
      fail("\{size}: \{v} \{a}")
    }
  }
}

///|
/// The app's numbers for the test designs `strip-round-reduce`, `reduced-strip-round-parameter`
/// and `reduced-two-strips-unequal`, and for two made for this test (`fit-narrow` and
/// `fit-narrow-step`).
test "blends that leave nothing of a face" {
  let agrees = (
    name : String,
    made : Dressed,
    app : (Double, Double),
    counts : (Int32, Int32, Int32),
  ) => {
    let (v, a) = measure(made.body)
    guard close(v, app.0, 1.0e-10) && close(a, app.1, 1.0e-10) else {
      fail("\{name}: \{v} \{a}")
    }
    let b = made.body
    let n = (b.faces.length(), b.edges.length(), b.vertices.length())
    guard n == counts else { fail("\{name}: \{n.0} \{n.1} \{n.2}") }
  }
  let cube = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(20.0, 20.0, 20.0)).brep
  let cut = (b, p, d) => chamfer(b, EdgePicks::at([p]), d).body
  let left = c => cut(cube, v3(0.0, 20.0, 10.0), c)
  let edges = c => [v3(c, 20.0, 10.0), v3(0.0, 20.0 - c, 10.0)]
  let round = (b, points, r) => fillet(b, EdgePicks::at(points), r)
  agrees(
    "strip",
    round(left(0.2), edges(0.2), 0.4),
    (7999.31327412, 2396.49769803),
    (7, 15, 10),
  )
  agrees(
    "wide",
    round(left(1.0), edges(1.0), 3.0),
    (7961.37166941, 2370.38494655),
    (7, 15, 10),
  )
  let two = cut(left(1.0), v3(20.0, 0.0, 10.0), 2.0)
  agrees(
    "two strips",
    round(two, [..edges(1.0), v3(18.0, 0.0, 10.0), v3(20.0, 2.0, 10.0)], 3.0),
    (7934.85253374, 2347.89568348),
    (11, 27, 18),
  )
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 20.0)).brep
  let wide = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 40.0, 20.535)).brep
  agrees(
    "both sides",
    round(block, [v3(20.0, 0.0, 20.0)], 25.0),
    (10702.0265796, 3262.77360842),
    (5, 9, 6),
  )
  agrees(
    "one side",
    round(wide, [v3(20.0, 0.0, 20.535)], 25.0),
    (27514.806374, 5772.29502106),
    (6, 12, 8),
  )
}

///|
/// The app's numbers for the test designs `cut-corner-consume-reduce` and
/// `cut-corner-top-round-reduce`.
test "blends of a cut corner" {
  let cube = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(20.0, 20.0, 20.0)).brep
  let cut = d => chamfer(cube, EdgePicks::at([v3(20.0, 0.0, 10.0)]), d).body
  for
    c in [
      (
        0.2,
        1.0,
        [v3(19.8, 0.0, 10.0), v3(20.0, 0.2, 10.0)],
        (7987.29129409, 2373.46238144),
        (10, 21, 13),
      ),
      (0.5, 2.0, [], (7964.06329709, 2357.6143591), (10, 22, 14)),
    ] {
    let (d, r, more, app, counts) = c
    let top = [
      v3(10.0, 0.0, 20.0),
      v3(20.0 - d / 2.0, d / 2.0, 20.0),
      v3(20.0, 10.0, 20.0),
    ]
    let b = fillet(cut(d), EdgePicks::at([..top, ..more]), r).body
    let (v, a) = measure(b)
    guard close(v, app.0, 1.0e-10) && close(a, app.1, 1.0e-9) else {
      fail("\{d}: \{v} \{a}")
    }
    let n = (b.faces.length(), b.edges.length(), b.vertices.length())
    guard n == counts else { fail("\{d}: \{n.0} \{n.1} \{n.2}") }
  }
}

///|
/// The tab of the original's `narrow_bevelled_end_chamfer_saved.rs`: a blend wider than the
/// bevel its edge ends on stops where the bevel does.
test "blends past a narrow bevelled end" {
  let tab = far => {
    let outline = @values.Loop2::polygon([
      v2(-far, -7.0),
      v2(-63.0, -7.0),
      v2(-60.0, -10.0),
      v2(0.0, -10.0),
      v2(0.0, 10.0),
      v2(-60.0, 10.0),
      v2(-63.0, 7.0),
      v2(-far, 7.0),
    ])
    let made = @extrude.extrude_region(
      @values.plane_xy,
      { outer: outline, holes: [], },
      0.0,
      20.0,
    ) catch {
      _ => raise Broken("no tab")
    }
    made.brep
  }
  let edges = EdgePicks::at([v3(-30.0, -10.0, 0.0), v3(-30.0, 10.0, 0.0)])
  let made = chamfer(tab(73.0), edges, 8.0).body
  assert_eq(made.faces.length(), 14)
  assert_true(close(measure(made).0, 23851.0, 1.0e-11))
  // the round's section at the depth t into the bevel, to its end at 3
  let r = 5.0
  let section = (t : Double) => {
    let q = r - t
    r * q - (q * (r * r - q * q).sqrt() + r * r * @det.asin(q / r)) / 2.0
  }
  let mut ends = 0.0
  gauss(0.0, 3.0, (t, w) => ends += w * section(t))
  let made = fillet(tab(73.0), edges, r).body
  assert_true(
    close(measure(made).0, 27820.0 - 2.0 * (60.0 * section(0.0) + ends), 1.0e-7),
  )
  // past the narrow end's own end the original has another size
  refused_too_large(() => fillet(tab(65.0), edges, 8.0))
  // at a groove across the edge both end on its wall, as the app's do
  let bar = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 10.0, 10.0)).brep
  let slot = @primitives.make_box(v3(20.0, -1.0, 9.5), v3(3.0, 12.0, 2.0)).brep
  let slotted = less(bar, slot)
  let edge = EdgePicks::at([v3(10.0, 0.0, 10.0)])
  // the triangle of the chamfer's section, 0.875 of it above the groove's floor and 1.125 below
  measures(
    "chamfer",
    chamfer(slotted, edge, 2.0).body,
    2985.0 - 20.0 * 2.0,
    1407.0 - 80.0 + 40.0 * 2.0.sqrt() - 2.0 - 0.875 + 1.125,
    1.0e-9,
  )
  measures(
    "round",
    fillet(slotted, edge, 2.0).body,
    2985.0 - 20.0 * (4.0 - 3.141592653589793),
    1388.738476579751,
    1.0e-9,
  )
}

///|
fn refused_too_large(make : () -> Dressed raise DressError) -> Unit raise {
  let made = Some(make()) catch {
    e => {
      assert_true(e.is_too_large())
      None
    }
  }
  assert_true(made is None)
}
