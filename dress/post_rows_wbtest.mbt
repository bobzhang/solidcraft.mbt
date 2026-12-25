// New in this port, not ported: chamfers and rounds of an edge with several posts beside it, with
// the numbers SolidCraft 1.0.1's own app gives for the same designs.

///|
priv enum Post {
  /// Its axis (x, y), radius and foot.
  Pin(Double, Double, Double, Double)
  /// Its corner and sides.
  Block(Double, Double, Double, Double)
}

///|
/// `body`, whose top is at 10, with posts up to 13.
fn with_posts(body : @brep.Brep, posts : Array[Post]) -> @brep.Brep raise {
  let mut body = body
  for post in posts {
    let it = match post {
      Pin(x, y, r, foot) => pin(r, 13.0 - foot, x, y, foot)
      Block(x, y, l, w) => a_box((x, y, 9.0), (l, w, 4.0))
    }
    body = combined(body, it, Union).0
  }
  body
}

///|
/// Posts with flat sides hang over a chamfer that ends within them, and round ones are carried down
/// to it: all are, where a round one stood less deep in the plate than the chamfer goes there.
test "a chamfer beside posts of several kinds" {
  let plate = a_box((0.0, 0.0, 0.0), (40.0, 20.0, 10.0))
  let edge = at_points([(1.0, 0.0, 10.0)])
  let block = Block(25.0, 1.2, 1.0, 2.0)
  for
    case in [
      (
        "a pin and a block",
        [Pin(10.0, 2.75, 1.5, 9.0), block],
        2.2,
        (7931.1604853306, 2793.3032098),
        (15, 37, 24),
      ),
      (
        "a pin not sunk so deep and a block",
        [Pin(10.0, 2.65, 1.5, 9.0), block],
        2.2,
        (7931.8667699904, 2793.14113213),
        (14, 36, 24),
      ),
      (
        "a pin sunk deeper",
        [Pin(10.0, 2.5, 1.5, 8.0), Block(25.0, 1.5, 1.0, 2.0)],
        2.5,
        (7904.4557504117, 2786.48173855),
        (15, 37, 24),
      ),
      (
        "a pin hardly sunk",
        [Pin(10.0, 3.15, 1.5, 9.5), block],
        2.2,
        (7931.1046249419, 2792.06331678),
        (14, 36, 24),
      ),
      (
        "a pin between blocks",
        [
          Block(8.0, 1.2, 1.0, 2.0),
          Pin(19.0, 2.0, 1.0, 9.0),
          Block(30.0, 1.2, 1.0, 2.0),
        ],
        2.2,
        (7926.6454700203, 2803.48515651),
        (19, 51, 34),
      ),
      (
        "a post of round and flat walls and a block",
        [Pin(10.0, 1.5, 1.0, 9.0), Block(9.0, 1.5, 2.0, 2.0), block],
        2.2,
        (7925.9123889804, 2796.97715363),
        (19, 47, 30),
      ),
      (
        "one of those and a pin",
        [
          Pin(10.0, 1.5, 1.0, 9.0),
          Block(9.0, 1.5, 2.0, 2.0),
          Pin(25.0, 2.0, 1.0, 9.0),
        ],
        2.2,
        (7932.6140830961, 2795.19693232),
        (14, 36, 24),
      ),
      (
        "a block all within the chamfer and a pin",
        [Block(10.0, 0.6, 1.0, 0.8), Pin(25.0, 2.0, 1.0, 9.0)],
        2.2,
        (7917.0054700203, 2779.10221278),
        (14, 33, 22),
      ),
    ] {
    let (name, posts, d, (volume, area), counts) = case
    let made = chamfer(with_posts(plate, posts), edge, d).body
    measures(name, made, volume, area, 1.0e-8)
    assert_eq(counted(made), counts)
  }
  // refused: a pin all within the chamfer beside a block that hangs over it; the round wall alone of
  // a post that has flat ones
  let square = a_box((0.0, 0.0, 0.0), (40.0, 40.0, 10.0))
  for
    case in [
      (plate, [Pin(10.0, 1.2, 0.6, 9.0), block], edge, 2.2, "1.799"),
      (
        square,
        [
          Pin(15.0, 38.0, 1.0, 9.0),
          Block(14.0, 36.0, 2.0, 2.0),
          Pin(28.0, 38.0, 1.0, 9.0),
        ],
        at_points([(1.0, 40.0, 10.0)]),
        1.65798,
        "1",
      ),
    ] {
    let (body, posts, edge, d, largest) = case
    let why = try chamfer(with_posts(body, posts), edge, d) catch {
      Refused(why) => why
      e => e.to_string()
    } noraise {
      _ => "built"
    }
    assert_eq(
      why,
      "the chamfer is larger than the faces beside its edges allow; the largest distance that fits is \{largest} mm",
    )
  }
}

///|
/// Such a post hangs over the chamfer of a curved edge that reaches the round wall alone where that
/// has its seam within the chamfer, and is carried down where it hasn't. (Of a post that is carried
/// down the app counts two edges and a corner less: its band is in two faces of one cone.)
test "a chamfer of a curved edge beside a post by where the post's seam is" {
  let rod = pin(10.0, 10.0, 0.0, 0.0, 0.0)
  for
    case in [
      (
        "seam away from it",
        [Pin(0.0, -8.0, 1.0, 9.0), Block(-1.0, -8.0, 2.0, 2.0)],
        1.60522,
        (3081.8956085419, 1222.24835738),
        (9, 20, 13),
      ),
      (
        "seam within it",
        [Pin(8.0, 0.0, 1.0, 9.0), Block(6.0, -1.0, 2.0, 2.0)],
        1.456,
        (3094.9375969765, 1228.84028969),
        (10, 21, 13),
      ),
      (
        "seam on the far side",
        [Pin(-8.0, 0.0, 1.0, 9.0), Block(-8.0, -1.0, 2.0, 2.0)],
        1.32333,
        (3105.7617203177, 1233.30598975),
        (9, 20, 13),
      ),
    ] {
    let (name, posts, d, (volume, area), counts) = case
    let edge = at_points([(10.0, 0.0, 10.0)])
    let made = chamfer(with_posts(rod, posts), edge, d).body
    measures(name, made, volume, area, 1.0e-8)
    assert_eq(counted(made), counts)
  }
}

///|
/// Beside a second post within its reach the app goes only part of the way round the rim: that is
/// left.
test "a round of a curved edge beside two posts" {
  let rod = pin(11.0, 10.0, 0.0, 0.0, 0.0)
  let edge = at_points([(11.0, 0.0, 10.0)])
  for
    posts in [
      [Pin(0.0, -10.3, 0.6, 9.0), Pin(0.0, 8.9, 0.9, 9.0)],
      [Pin(0.0, -8.9, 0.9, 9.0), Pin(0.0, 8.05, 0.9, 9.0)],
      // (one the app rounds all the way round, left with those it doesn't)
      [Pin(0.0, -8.9, 0.9, 9.0), Pin(0.0, 7.7, 0.9, 9.0)],
    ] {
    let left = try fillet(with_posts(rod, posts), edge, 2.0) catch {
      NotCovered(_) => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(left)
  }
}
