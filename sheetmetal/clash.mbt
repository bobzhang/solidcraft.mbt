// New in this port: a sheet that runs into itself, folded or laid flat. The original builds it
// without a word; here it says so, and nothing is cut from it later. (Flanges in holes the original
// checks laid flat, `refuse_overlaps` of crates/doc/src/sheet_surface.rs: its cases all come here as
// not covered.)

///|
/// What a sheet that runs into itself when folded says.
const CROSSED : String = "the sheet runs into itself when folded: its volume counts what overlaps twice"

///|
/// What a sheet whose pieces overlap laid flat says.
const LAPPED : String = "the sheet overlaps itself laid flat: its volume counts what overlaps twice"

///|
/// How deep one piece must reach into another to run into it, as a share of the sheet's size.
const INTO : Double = 1.0e-6

///|
/// How many places along an edge are looked at where a bend is met.
const LOOKS : Int32 = 400

///|
/// A piece of the sheet in space, by its flat and where that lies.
priv struct Lump {
  region : @values.Region2
  lay : Lay
  /// Its edges as chords in space, each with the way the edge itself takes from its start (0) to its
  /// end (1): a chord cuts across what lies beside a curved one.
  chords : Array[(@values.Vec3, @values.Vec3, (Double) -> @values.Vec3)]
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
fn Lump::of(
  region : @values.Region2,
  lay : Lay,
  rule : Rule,
) -> Lump raise SheetError {
  let chords : Array[(@values.Vec3, @values.Vec3, (Double) -> @values.Vec3)] = []
  let straight = (a : @values.Vec3, b : @values.Vec3) => {
    chords.push((a, b, f => a.lerp(b, f)))
  }
  for s in edges_of(region) {
    let n = match (lay, s) {
      (Level(_, _), Line(..)) => 1
      _ => 16
    }
    // half way through too: like pieces in one plane have no other edge inside each other
    for depth in [0.0, rule.thickness / 2.0, rule.thickness] {
      for i in 0..<n {
        let f = (k : Double) => {
          lay.point(
            rule,
            s.point_at((i.to_double() + k) / n.to_double()),
            depth,
          )
        }
        chords.push((f(0.0), f(1.0), f))
      }
    }
    straight(
      lay.point(rule, s.start(), 0.0),
      lay.point(rule, s.start(), rule.thickness),
    )
  }
  let mid = inside_point(region)
  straight(lay.point(rule, mid, 0.0), lay.point(rule, mid, rule.thickness))
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  for c in chords {
    for p in [c.0, c.1] {
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  { region, lay, chords, lo, hi, }
}

///|
/// A point of space as the lump's flat has it, and its depth in the sheet.
fn Lay::flat_point(
  self : Lay,
  rule : Rule,
  p : @values.Vec3,
) -> (@values.Vec2, Double) {
  match self {
    Level(back, place) => {
      let q = place.inverse().point(p)
      (back.inverse().point(v2(q.x, q.y)), q.z)
    }
    Round(frame, joint, bend, place) => {
      let q = place.inverse().point(p)
      let d = v2(q.x, q.y) - joint.a.origin
      let sign = if bend.toward { 1.0 } else { -1.0 }
      let sheet = bend.surface_radius(rule)
      let out = sheet - sign * q.z
      let up = bend.setback(rule) - d.dot2(joint.a.dir.left())
      // the turn nearest the bend's middle: a roll goes past half a turn
      let phi = @det.atan2(up, out)
      let phi = if phi < bend.angle / 2.0 - PI { phi + TAU } else { phi }
      let depth = sign * (sheet - (out * out + up * up).sqrt())
      let v = phi * bend.neutral(rule) - bend.setback(rule)
      (frame.at(d.dot2(joint.a.dir), v), depth)
    }
    Conical(c) => c.flat_point(p)
  }
}

///|
/// Whether `p` lies more than `by` inside the region.
fn well_inside(r : @values.Region2, p : @values.Vec2, by : Double) -> Bool {
  r.holds(p) &&
  edges_of(r).all(s => {
    s.point_at(fmax(0.0, fmin(1.0, s.closest_param(p)))).dist2(p) > by
  })
}

///|
/// Whether an edge of `self` runs through the material of `other`.
fn Lump::runs_into(
  self : Lump,
  other : Lump,
  rule : Rule,
  by : Double,
) -> Bool raise SheetError {
  let t = rule.thickness
  for c in self.chords {
    let (a, b, way) = c
    if fmax(a.x, b.x) < other.lo.x ||
      fmin(a.x, b.x) > other.hi.x ||
      fmax(a.y, b.y) < other.lo.y ||
      fmin(a.y, b.y) > other.hi.y ||
      fmax(a.z, b.z) < other.lo.z ||
      fmin(a.z, b.z) > other.hi.z {
      continue
    }
    let inside = (p : @values.Vec3) => {
      let (q, depth) = other.lay.flat_point(rule, p)
      depth > by && depth < t - by && well_inside(other.region, q, by)
    }
    match other.lay {
      Level(_, _) => {
        // the stretch of it between the piece's faces, parted where it crosses the outline
        let (p, za) = other.lay.flat_point(rule, a)
        let (q, zb) = other.lay.flat_point(rule, b)
        let mut from = 0.0
        let mut to = 1.0
        if (zb - za).abs() > 1.0e-12 {
          let (x, y) = ((by - za) / (zb - za), (t - by - za) / (zb - za))
          from = fmax(from, fmin(x, y))
          to = fmin(to, fmax(x, y))
        } else if za <= by || za >= t - by {
          continue
        }
        if from >= to {
          continue
        }
        let at = (f : Double) => p + (q - p).scale(f)
        let (p, q) = (at(from), at(to))
        let l = p.dist2(q)
        let ts = [0.0, 1.0]
        if l > by {
          let line : @values.Seg2 = Line(a=p, b=q)
          for s in edges_of(other.region) {
            for m in meetings(line, s) {
              ts.push(m.dist2(p) / l)
            }
          }
        }
        ts.sort()
        for i in 1..<ts.length() {
          let f = (ts[i - 1] + ts[i]) / 2.0
          let m = p + (q - p).scale(f)
          if well_inside(other.region, m, by) &&
            inside(way(from + (to - from) * f)) {
            return true
          }
        }
      }
      Round(_, _, _, _) | Conical(_) => {
        let n = fmin(a.dist(b) / t * 4.0 + 2.0, LOOKS.to_double()).to_int()
        for i in 0..<=n {
          if inside(way(i.to_double() / n.to_double())) {
            return true
          }
        }
      }
    }
  }
  false
}

///|
/// Whether the sheet's pieces run into each other as it lies. A flange that hangs in a hole and
/// overlaps the sheet laid flat is refused.
fn Sheet::crosses(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  laid_straight~ : Bool = false,
) -> Bool raise SheetError {
  if self.joints.is_empty() {
    return false
  }
  let boxes = pieces.map(p => {
    box_of(
      edges_of(p.1).fold(init=[], (all, s) => {
        let b = seg_box(s)
        all.push(b.0)
        all.push(b.1)
        all
      }),
    )
  })
  let size = boxes.fold(init=1.0, (m, b) => fmax(m, b.0.dist2(b.1)))
  let by = size * INTO
  // the zones of flanges that hang in a hole of the panel they bend from
  let hung = flat.zones.filter(z => {
    let (a, b) = z.panels
    let far = z.far.0.lerp2(z.far.1, 0.5)
    let near = z.near.0.lerp2(z.near.1, 0.5)
    let in_hole = (p : Int32, x : @values.Vec2) => {
      flat.panels
      .get(p)
      .map(r => {
        r.holes.any(h => {
          ({ outer: h.ccw(), holes: [], } : @values.Region2).holds(x)
        })
      })
      .unwrap_or(false)
    }
    in_hole(a, far) ||
    in_hole(b, near) ||
    in_hole(a, inside_point(at(flat.panels, b))) ||
    in_hole(b, inside_point(at(flat.panels, a)))
  })
  if self.unfolded || !hung.is_empty() {
    for i, p in pieces {
      for k in (i + 1)..<pieces.length() {
        let q = pieces[k]
        let ((al, ah), (bl, bh)) = (boxes[i], boxes[k])
        if ah.x < bl.x - by ||
          bh.x < al.x - by ||
          ah.y < bl.y - by ||
          bh.y < al.y - by {
          continue
        }
        if common(p.1, q.1).any(r => width_of(r) > by) {
          guard hung.is_empty() else {
            raise NotCovered("flanges that overlap in the flat pattern")
          }
          return true
        }
        // and what no bend joins may not touch, beside a flange in a hole
        if !hung.is_empty() &&
          p.0 is OfPanel(a) &&
          q.0 is OfPanel(b) &&
          a != b &&
          (
            share_edge(p.1, q.1) ||
            edges_of(p.1).any(s => away_from(q.1, s.start()) <= EDGE_TOL) ||
            edges_of(q.1).any(s => away_from(p.1, s.start()) <= EDGE_TOL)
          ) {
          raise NotCovered(
            "a flange in a hole that touches the sheet beside it when laid flat",
          )
        }
      }
    }
    for z in hung {
      for i in [z.panels.0, z.panels.1] {
        let ends : @values.Region2 = {
          outer: {
            segs: [Line(a=z.near.0, b=z.far.0), Line(a=z.near.1, b=z.far.1)],
          },
          holes: [],
        }
        if pieces.any(p => p.0 == OfPanel(i) && share_edge(ends, p.1)) {
          raise NotCovered("a flange in a hole with no bend relief")
        }
      }
    }
  }
  if self.unfolded {
    return false
  }
  let places = self.places()
  let lumps = pieces.map(p => {
    let lay = match p.0 {
      OfPanel(i) | TabOf(panel=i, ..) =>
        if laid_straight {
          Level(at(flat.places, i).inverse(), at(places, i))
        } else {
          at(self.panels, i).folded(at(flat.places, i), at(places, i))
        }
      OfZone(z) => {
        let zone = at(flat.zones, z)
        guard self.bend(zone.joint) is Some((joint, bend)) else {
          raise Broken("a zone of no bend")
        }
        Round(zone.frame, joint, bend, at(places, joint.a.panel))
      }
    }
    Lump::of(p.1, lay, self.rule)
  })
  for i, a in lumps {
    for k in (i + 1)..<lumps.length() {
      let b = lumps[k]
      if a.hi.x < b.lo.x + by ||
        b.hi.x < a.lo.x + by ||
        a.hi.y < b.lo.y + by ||
        b.hi.y < a.lo.y + by ||
        a.hi.z < b.lo.z + by ||
        b.hi.z < a.lo.z + by {
        continue
      }
      if a.runs_into(b, self.rule, by) || b.runs_into(a, self.rule, by) {
        return true
      }
    }
  }
  false
}

///|
/// Whether the sheet has a roll for a panel that would run into another piece if it lay straight at
/// its start. Some cuts of such sheets leave another area than in SolidCraft, which isn't explained
/// yet.
pub fn Sheet::rolls_on(self : Sheet) -> Bool raise SheetError {
  if self.unfolded {
    return false
  }
  let flat = self.flat()
  let pieces = flat.pieces()
  pieces.append(self.loose_pieces(flat))
  self.crosses(flat, pieces, laid_straight=true)
}

///|
/// Refuses the body of a sheet that runs into itself with edges of its pieces on one another: how
/// their faces join there is ambiguous.
fn refuse_shared_edges(body : @brep.Brep, by : Double) -> Unit raise SheetError {
  let ends = []
  for e in body.edges {
    let (a, b) = e.vertices
    ends.push((at(body.vertices, a).point, at(body.vertices, b).point))
  }
  for i, e in ends {
    for k in (i + 1)..<ends.length() {
      let g = ends[k]
      let apart = (p : @values.Vec3, q : @values.Vec3) => (p - q).len()
      if fmin(
          fmax(apart(e.0, g.0), apart(e.1, g.1)),
          fmax(apart(e.0, g.1), apart(e.1, g.0)),
        ) <=
        by {
        raise NotCovered("a sheet whose pieces meet edge on edge when folded")
      }
    }
  }
}
