// The holes and slots of a board: those that are wholly in it, with vias apart. Ported from
// `Holes` and `fit_guessed_places` of `crates/engine/src/cmd/board_import.rs`.

///|
/// A plated hole as small as this, in mm, is taken as a via when the file doesn't say.
const VIA_MAX : Double = 0.5

///|
priv struct Holes {
  geometry : Array[Geom]
  mut hits : Int32
  /// Holes from side to side for the copper alone: hundreds of tiny ones, so not cut.
  vias : Array[Geom]
  mut slots : Int32
  mut skipped : Int32
  /// A point on the wall of each plated hole and straight slot.
  plated : Array[Vec2]
}

///|
fn usable(diameter : Double, points : Array[Vec2]) -> Bool {
  diameter.is_finite() && diameter > JOIN && points.all(p => p.is_finite())
}

///|
/// The holes of the drill files that are in the board.
fn Holes::pick(
  outline : Outline,
  drills : @gerber.Drills,
  said : Array[String],
) -> Holes {
  let out : Holes = {
    geometry: [],
    hits: 0,
    vias: [],
    slots: 0,
    skipped: 0,
    plated: [],
  }
  // By place and size in steps of `JOIN`: a hole drilled twice is one.
  let seen = Set([])
  let mut repeated = 0
  let again = (a : Vec2, b : Vec2?, d : Double) => {
    let step = (v : Double) => @values.round_half_away(v / JOIN)
    let key = (
      step(a.x),
      step(a.y),
      step(d),
      b.map(b => (step(b.x), step(b.y))),
    )
    let known = seen.contains(key)
    seen.insert(key)
    known
  }
  let skip = (why : String) => {
    said.push(why)
    out.skipped += 1
  }
  for h in drills.hits {
    let r = h.diameter / 2.0
    if !usable(h.diameter, [h.at]) {
      skip(
        "skipped a hole at \{place(h.at)} whose diameter is not a usable size",
      )
    } else if again(h.at, None, h.diameter) {
      repeated += 1
      out.skipped += 1
    } else if !outline.fits_hole(h.at, r) {
      skip(
        "skipped the \{mm(h.diameter)} mm hole at \{place(h.at)}: it is not wholly inside the board",
      )
    } else if h.plated != Some(false) && h.via.unwrap_or(h.diameter <= VIA_MAX) {
      out.vias.push(Circle(h.at, r))
    } else {
      out.geometry.push(Circle(h.at, r))
      out.hits += 1
      if h.plated == Some(true) {
        out.plated.push(h.at + vec2(r, 0.0))
      }
    }
  }
  for s in drills.slots {
    let r = s.diameter / 2.0
    let along = if s.a.dist(s.b) > JOIN {
      (s.b - s.a).normalized()
    } else {
      None
    }
    guard along is Some(along) else {
      // Without a length it is a hole.
      if !usable(s.diameter, [s.a]) {
        skip("skipped a slot at \{place(s.a)} whose width is not a usable size")
      } else if again(s.a, None, s.diameter) {
        repeated += 1
        out.skipped += 1
      } else if !outline.fits_hole(s.a, r) {
        skip(
          "skipped the \{mm(s.diameter)} mm slot at \{place(s.a)}: it is not wholly inside the board",
        )
      } else {
        out.geometry.push(Circle(s.a, r))
        out.hits += 1
        if s.plated == Some(true) {
          out.plated.push(s.a + vec2(r, 0.0))
        }
      }
      continue
    }
    if !usable(s.diameter, [s.a, s.b]) {
      skip(
        "skipped a slot from \{place(s.a)} to \{place(s.b)} whose width is not a usable size",
      )
    } else if again(s.a, Some(s.b), s.diameter) {
      repeated += 1
      out.skipped += 1
    } else if !outline.fits_slot(s.a, s.b, r) {
      skip(
        "skipped the \{mm(s.diameter)} mm slot from \{place(s.a)} to \{place(s.b)}: it is not wholly inside the board",
      )
    } else {
      // Two sides, and half a circle round each end.
      let n = along.perp().scale(r)
      out.geometry.append([
        Line(s.a + n, s.b + n),
        Arc(c=s.b, a=s.b - n, b=s.b + n),
        Line(s.b - n, s.a - n),
        Arc(c=s.a, a=s.a + n, b=s.a - n),
      ])
      out.slots += 1
      if s.plated == Some(true) {
        out.plated.push((s.a + s.b).scale(0.5) + n)
      }
    }
  }
  for arc in drills.arcs {
    let sides = if usable(arc.diameter, [arc.c, arc.a, arc.b]) {
      arc.outline()
    } else {
      []
    }
    if sides.is_empty() || !(arc.c.dist(arc.a) > JOIN) {
      skip(
        "skipped a curved slot from \{place(arc.a)} to \{place(arc.b)} that can't be a slot",
      )
    } else if !outline.fits_arc(
        round_edge(arc.c, arc.a, arc.b),
        arc.diameter / 2.0,
      ) {
      skip(
        "skipped the \{mm(arc.diameter)} mm curved slot from \{place(arc.a)} to \{place(arc.b)}: it is not wholly inside the board",
      )
    } else {
      out.geometry.append(sides)
      out.slots += 1
    }
  }
  if repeated > 0 {
    said.push(
      "\{repeated} holes or slots drilled twice at the same place were made once",
    )
  }
  out
}

///|
/// A file that doesn't say how many decimals its places have is read with the usual number. With
/// one more or one fewer it is ten times out: of the three, the one that puts the most holes into
/// the box around the outline.
fn fitted(
  drills : @gerber.Drills,
  decimals : Int32,
  box : (Vec2, Vec2),
  file : String,
  said : Array[String],
) -> @gerber.Drills {
  let (low, high) = box
  let inside = (k : Double) => {
    let within = (p : Vec2) => {
      let p = p.scale(k)
      p.x >= low.x && p.x <= high.x && p.y >= low.y && p.y <= high.y
    }
    let mut n = 0
    for h in drills.hits {
      if within(h.at) {
        n += 1
      }
    }
    for s in drills.slots {
      if within(s.a) {
        n += 1
      }
    }
    for a in drills.arcs {
      if within(a.a) {
        n += 1
      }
    }
    n
  }
  let usual = inside(1.0)
  let more = inside(0.1)
  let fewer = inside(10.0)
  let (k, places) = if more > usual && more >= fewer {
    (0.1, decimals + 1)
  } else if fewer > usual {
    (10.0, Int32::max(decimals - 1, 0))
  } else {
    return drills
  }
  said.push(
    "\{file}: the file doesn't say how many decimal places its coordinates have; they were read with \{places}, not the usual \{decimals}, which puts the holes on the board",
  )
  let out = @gerber.Drills::new()
  for h in drills.hits {
    out.hits.push({ ..h, at: h.at.scale(k), })
  }
  for s in drills.slots {
    out.slots.push({ ..s, a: s.a.scale(k), b: s.b.scale(k), })
  }
  for a in drills.arcs {
    out.arcs.push({ ..a, c: a.c.scale(k), a: a.a.scale(k), b: a.b.scale(k), })
  }
  out
}

///|
/// A length with three decimals at most.
fn mm(v : Double) -> String {
  let text = @dxf.fixed(v, 3).trim_end(chars="0").trim_end(chars=".").to_owned()
  if text == "-0" {
    "0"
  } else {
    text
  }
}

///|
fn place(p : Vec2) -> String {
  "(\{mm(p.x)}, \{mm(p.y)})"
}
