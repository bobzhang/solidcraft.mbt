// Fills that SolidCraft 0.70 refuses. It can't always tell on which side of an outline a line of a
// pattern runs that goes through a corner or along a side, or whose dash ends exactly on the outline;
// it exports no sheet with such a fill. This port draws them, as SolidCraft's source does.

///|
/// What counts as exactly there, in millimetres of paper.
let exactly = 1.0e-10

///|
/// How far the straight sides that stand for an outline may be from it, in millimetres of paper.
let hatched_within = 0.05

///|
/// A family of a pattern: lines `apart` from one another, each `along` further than the last, with
/// `ends` where dashes begin and end in each `period`.
priv struct Hatching {
  way : @values.Vec2
  origin : @values.Vec2
  along : Double
  apart : Double
  ends : Array[Double]
  period : Double
}

///|
fn Hatching::read(json : Json) -> Hatching? {
  guard json
    is Object(
      {
        "angle": Number(angle, ..),
        "origin": Array([Number(x, ..), Number(y, ..)]),
        "delta_x": Number(along, ..),
        "delta_y": Number(apart, ..),
        "dashes": Array(dashes),
        ..
      },
    ) &&
    apart != 0.0 else {
    return None
  }
  let ends = [0.0]
  for d in dashes {
    if d is Number(d, ..) {
      ends.push(ends[ends.length() - 1] + d.abs())
    }
  }
  let along_x = @math.cos(angle)
  let along_y = @math.sin(angle)
  // At 45 degrees both parts are the same number.
  let along_y = if (along_x.abs() - along_y.abs()).abs() <= 1.0e-15 {
    if along_y < 0.0 {
      -along_x.abs()
    } else {
      along_x.abs()
    }
  } else {
    along_y
  }
  Some({
    way: { x: along_x, y: along_y, },
    origin: { x, y, },
    along,
    apart,
    period: ends[ends.length() - 1],
    ends,
  })
}

///|
/// How far `p` is from the family's first line.
fn Hatching::height(self : Hatching, p : @values.Vec2) -> Double {
  let q = p - self.origin
  self.way.x * q.y - self.way.y * q.x
}

///|
/// Whether a dash of the line numbered `k` begins or ends at `p`, a point of it.
fn Hatching::ends_at(self : Hatching, k : Double, p : @values.Vec2) -> Bool {
  if self.period <= 0.0 {
    return false
  }
  let u = self.way.dot(p - self.origin) - k * self.along
  let u = u - (u / self.period).floor() * self.period
  self.ends.iter().any(e => (u - e).abs() <= exactly)
}

///|
/// Whether a coordinate has at most six decimals, as those that are typed or on a grid.
fn six_decimals(x : Double) -> Bool {
  let n = x * 1.0e6
  (n - n.round()).abs() <= 1.0e-6
}

///|
/// Whether a line of the family meets one of the curves in a way SolidCraft may refuse.
fn Hatching::touches(self : Hatching, curves : Array[@values.Seg2]) -> Bool {
  // The numbers of the lines between two heights.
  let lines = (a : Double, b : Double) => {
    let (a, b) = (a / self.apart, b / self.apart)
    let (low, high) = if a < b { (a, b) } else { (b, a) }
    let out = []
    let mut k = low.ceil()
    while k <= high && out.length() < 20000 {
      out.push(k)
      k += 1.0
    }
    out
  }
  for s in curves {
    // A circle has no corner where it starts. SolidCraft copes with a corner that is exactly on a line,
    // not with one that is off by a rounding, as most points worked out on a circle are.
    if curves.length() > 1 {
      let p = @profile.Seg2Geom::start(s)
      let line = (self.height(p) / self.apart).round() * self.apart
      let q = p - self.origin
      // In this order the small part isn't lost.
      let off = -self.way.y * q.x - line + self.way.x * q.y
      if off.abs() <= exactly &&
        !(off == 0.0 && six_decimals(p.x) && six_decimals(p.y)) {
        return true
      }
    }
    match s {
      Line(a~, b~) => {
        let (ha, hb) = (self.height(a), self.height(b))
        if (hb - ha).abs() <= exactly {
          continue
        }
        for k in lines(ha, hb) {
          let p = a + (b - a).scale((k * self.apart - ha) / (hb - ha))
          if self.ends_at(k, p) {
            return true
          }
        }
      }
      Arc(center~, radius~, ..) => {
        let middle = self.height(center)
        for k in lines(middle - radius - exactly, middle + radius + exactly) {
          let off = k * self.apart - middle
          if (off.abs() - radius).abs() <= exactly {
            return true
          }
          let half = (radius * radius - off * off).sqrt()
          let foot : @values.Vec2 = {
            x: center.x - self.way.y * off,
            y: center.y + self.way.x * off,
          }
          for side in [-half, half] {
            if self.ends_at(k, foot + self.way.scale(side)) {
              return true
            }
          }
        }
      }
      // A line meets another curve exactly there only by chance.
      _ => ()
    }
  }
  false
}

///|
/// The fills of a sheet that SolidCraft 0.70 may refuse to export.
fn fills_at_risk(
  d : @drawing.Drawing,
  fills : Array[@drawing.DrawnFill],
  model : @build.Model,
) -> Array[Json] {
  let families : Map[String, Array[Hatching]] = Map([])
  if d.to_json() is Object({ "patterns": Array(patterns), .. }) {
    for p in patterns {
      if p
        is Object(
          {
            "id": String(id),
            "pattern": Object({ "families": Array(all), .. }),
            ..
          },
        ) {
        families[id] = all.filter_map(Hatching::read)
      }
    }
  }
  let out = []
  for f in fills {
    guard f.look is Pattern(pattern, ..) &&
      id_text(pattern) is String(pattern) &&
      families.get(pattern) is Some(families) else {
      continue
    }
    let (outlines, _) = d.fill_outlines(f.sketch, model~) catch {
      _ => continue
    }
    guard outlines
      .iter()
      .find_first(o => o.outer == f.outer && o.holes == f.holes)
      is Some(o) else {
      continue
    }
    let loops = [o.region.outer, ..o.region.holes]
    // Only an outline of nothing but arcs is hatched as it is; others with straight sides.
    let round = loops.iter().all(l => l.segs.iter().all(s => s is Arc(..)))
    let curves = loops.map(l => {
      if round {
        l.segs
      } else {
        @profile.Loop2Geom::polyline(l, hatched_within)
        .edges()
        .map(e => @values.Seg2::Line(a=e.0, b=e.1))
        .collect()
      }
    })
    if families.iter().any(h => curves.iter().any(c => h.touches(c))) {
      out.push(id_text(f.id))
    }
  }
  out
}
