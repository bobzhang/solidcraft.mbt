// What a sheet is: flat panels, and the bends and rips that join and part them. The model of
// crates/feature-sheet-metal/src/data.rs (its planar part) and `SurfaceSheet` of
// crates/doc/src/sheet_surface_convert.rs.

///|
/// A straight stretch of a panel: a point and a unit direction in the panel's chart.
priv struct Anchor {
  panel : Int32
  origin : @values.Vec2
  dir : @values.Vec2
}

///|
fn Anchor::point(self : Anchor, s : Double) -> @values.Vec2 {
  self.origin + self.dir.scale(s)
}

///|
/// What a bend ends with.
#derive(Eq)
priv enum Relief {
  /// Nothing cut.
  Bare
  /// The bend stops short of a corner, both panels let go.
  Notched
  /// The end carries on both panels' sides.
  Outlined
  /// The end keeps off a plane: its normal along the joint, toward the material and toward the
  /// second panel, and its offset from the first anchor's origin.
  Torn(@values.Vec3, Double)
  Slot(width~ : Double, depth~ : Double, round~ : Bool)
}

///|
/// Which lines of its two panels a bend's anchors mark.
priv enum Datum {
  /// Where the panels' surfaces would meet.
  Sharp
  /// Where the bend starts and ends (a hem, which has no sharp).
  AtTangents
}

///|
/// What a bend that is a roll has as a panel of the sheet.
priv struct Roll {
  /// The panel's name, before and after the face's role.
  name : (String, String)
  /// Whether the axis of its cylinder runs the way of the joint's first anchor.
  along : Bool
}

///|
priv struct Bend {
  angle : Double
  radius : Double
  /// Whether the sheet turns toward its material, its surface outside the bend.
  toward : Bool
  datum : Datum
  length : Double
  /// Where its zone starts and ends along the anchors: on the first panel's tangent line, and
  /// on the second's.
  near : (Double, Double)
  far : (Double, Double)
  relief : (Relief, Relief)
  k_factor : Double?
  /// Set where it is a roll: a drawn arc of the sheet, that runs on into both its panels, and no bend.
  roll : Roll?
  /// Where a panel (0 the first, 1 the second) keeps what runs on in the bend's band past an end
  /// (0 or 1) though nothing of it lies beyond the band there: a cut took that later.
  keeps : Array[(Int32, Int32)]
}

///|
/// Two panels parted along an edge both have, each cut back from it.
priv struct Rip {
  a : (@values.Vec2, @values.Vec2)
  b : (@values.Vec2, @values.Vec2)
  turn : Double
  lap : Lap
  /// The role of the walls along it, where it is an edge of a converted body: `side(F1:+x|F1:+y)`.
  role : String?
  /// Where it runs along a curve; the ends and the turn are then those of its start.
  bowed : Bowed?
}

///|
priv enum Kind {
  Bent(Bend)
  Ripped(Rip)
  /// A roll and what runs on smoothly from it: how far, and where the second panel's chart lies in
  /// the first's when the sheet is folded.
  RunsOn(Double, @geom.Rigid3)
}

///|
/// The first panel's material lies on the left of its anchor, the second's on the right.
priv struct Joint {
  a : Anchor
  b : Anchor
  kind : Kind
}

///|
/// What made a panel's edges, for the names of its walls.
priv enum Source {
  /// From a sketch or a face: each edge of the outline and the role of the wall along it
  /// (`side:l1`).
  Drawn(Array[(@values.Seg2, String)])
  /// By a bend.
  ByBend
  /// From an open profile's line, with others by bends.
  Lined
  /// By a fold, from another panel: which, the fold, and its place among the fold's pieces.
  Parted(Int32, String, Int32)
  /// From a body's face: each edge of its outline that keeps a wall, and the wall's role.
  Taken(Array[(@values.Seg2, String)])
}

///|
priv struct Panel {
  /// The panel's name without its face's role: a prefix, and what follows the role.
  name : (String, String)
  /// In the panel's chart: the sheet's surface, its material `thickness` deep along z.
  region : @values.Region2
  made : Source
  /// It has a place of its own: its maker put it there, and no fold turned it since.
  placed : Bool
  /// Where it is rolled, a tube or a part of one: the arc it is wound on.
  wound : Wound?
}

///|
/// What a rolled panel is wound on. Its outline is kept laid flat on its neutral surface.
priv enum Coiled {
  /// A cylinder, given as a bend is: it starts at the anchor of the joint's first panel, and its
  /// two panels are the rolled one. The outline runs along the axis and round it.
  Drum(Joint, Bend)
  /// A cone. The outline lies about its apex.
  Cone(Funnel)
}

///|
priv struct Wound {
  form : Coiled
  /// How much longer than on the sheet's surface an arc is laid flat; on a cone 1.
  stretch : Double
  /// For a part of a round face of a solid, a full turn to the other side of where its angle
  /// starts, in the flat: mm on a cylinder, degrees about the apex on a cone. Which corner the
  /// outline starts with decides on which turn it is laid.
  other : Double?
}

///|
/// What a cut left in a panel or across the flat: its edges in panel `panel`'s chart, with the
/// names of the walls along them, and what each was drawn with, along which pieces of a wall are
/// numbered.
priv struct Hole {
  panel : Int32
  segs : Array[(@values.Seg2, String, @values.Seg2?)]
  /// It was made in the folded sheet: its walls keep their names on a bend.
  folded : Bool
}

///|
/// What a face was made for. The panel of a bend's is the one the bend makes.
#derive(Eq)
priv enum Part {
  Face(Int32, Bool)
  Edge(Int32, String)
  Curve(Int32, Bool)
  End(Int32, Bool)
  TabFace(Int32, Bool)
  Relief(Int32, Int32)
  /// A bead's, and which of its faces.
  OnBead(Int32, String)
}

///|
/// A material taken out of the flat across bends, in the chart of `panel`.
priv struct Cut {
  panel : Int32
  region : @values.Region2
}

///|
/// Two bends that meet at a corner of a panel, and the relief cut there.
priv struct Corner {
  joints : (Int32, Int32)
  relief : CornerRelief
  size : Double
}

///|
/// A sheet metal body's own description, which every later sheet metal feature starts from.
/// It is a value: a feature gives a new one and leaves this as it was.
struct Sheet {
  rule : Rule
  /// Where panel 0's chart lies.
  place : @geom.Rigid3
  panels : Array[Panel]
  joints : Array[Joint]
  corners : Array[Corner]
  cuts : Array[Cut]
  holes : Array[Hole]
  /// Bend ends (by joint, and whether at the anchors' far end) that no corner may move.
  kept_ends : Array[(Int32, Bool)]
  /// Corner reliefs a feature asked for in place of the rule's, by joint, the latest last.
  corner_reliefs : Array[(Int32, CornerRelief, Double)]
  bend_reliefs : Array[(Int32, BendRelief)]
  /// Pieces a cut parted from a panel, in its chart.
  loose : Array[(Int32, @values.Region2)]
  /// The panel the flat is laid out from: unfolded, it stays where it is folded.
  laid : Int32
  /// Whether it was chosen as the largest of a converted body's.
  laid_by_size : Bool
  /// Where that panel's chart lies in the flat, once a fold has turned the panel itself.
  flat_place : @geom.Rigid3?
  /// The first panel of each further piece no bend joins to panel 0's, and where its chart lies.
  roots : Array[(Int32, @geom.Rigid3)]
  beads : Array[Bead]
  perforations : Array[Perforation]
  unfolded : Bool
  /// Its last build ran into itself.
  crossed : Bool
  /// The names of the faces it had when it was last built.
  known : Array[(Part, String)]
}

///|
fn Sheet::copy(self : Sheet) -> Sheet {
  {
    ..self,
    panels: self.panels.copy(),
    joints: self.joints.copy(),
    corners: self.corners.copy(),
    cuts: self.cuts.copy(),
    holes: self.holes.copy(),
    kept_ends: self.kept_ends.copy(),
    corner_reliefs: self.corner_reliefs.copy(),
    bend_reliefs: self.bend_reliefs.copy(),
    loose: self.loose.copy(),
    beads: self.beads.copy(),
    perforations: self.perforations.copy(),
  }
}

///|
/// Whether the sheet lies unfolded.
pub fn Sheet::is_unfolded(self : Sheet) -> Bool {
  self.unfolded
}

///|
/// Whether the sheet as last built runs into itself.
pub fn Sheet::is_crossed(self : Sheet) -> Bool {
  self.crossed
}

///|
pub fn Sheet::rule(self : Sheet) -> Rule {
  self.rule
}

///|
/// The sheet of a body that was moved, turned but not mirrored or scaled, by `by`.
pub fn Sheet::moved(self : Sheet, by : @geom.Rigid3) -> Sheet {
  {
    ..self,
    place: self.place.then(by),
    roots: self.roots.map(r => (r.0, r.1.then(by))),
    flat_place: self.flat_place.map(p => p.then(by)),
  }
}

///|
/// The sheet of a copied body, whose faces have other names: `as_named` gives each its own.
pub fn Sheet::renamed(self : Sheet, as_named : (String) -> String) -> Sheet {
  { ..self, known: self.known.map(k => (k.0, as_named(k.1))), }
}

///|
fn Bend::k(self : Bend, rule : Rule) -> Double {
  self.k_factor.unwrap_or(rule.k_factor)
}

///|
fn Bend::neutral(self : Bend, rule : Rule) -> Double {
  neutral_radius(
    radius=self.radius,
    thickness=rule.thickness,
    k_factor=self.k(rule),
  )
}

///|
fn Bend::allowance(self : Bend, rule : Rule) -> Double {
  self.angle * self.neutral(rule)
}

///|
/// The radius of the bend's face on the side of the sheet's surface.
fn Bend::surface_radius(self : Bend, rule : Rule) -> Double {
  if self.toward {
    self.radius + rule.thickness
  } else {
    self.radius
  }
}

///|
/// How far each anchor lies past its panel's tangent line.
fn Bend::setback(self : Bend, rule : Rule) -> Double {
  match self.datum {
    AtTangents => 0.0
    Sharp => self.surface_radius(rule) * @det.tan(self.angle / 2.0)
  }
}

///|
/// The point of the folded bend `phi` round from the first panel's tangent line, `depth` into
/// the sheet: along the first anchor's side, x toward the material and y toward the second panel.
/// `Wrap::at` of flat/fold.rs.
fn Bend::wrap(
  self : Bend,
  rule : Rule,
  phi : Double,
  depth : Double,
) -> @values.Vec2 {
  let sign = if self.toward { 1.0 } else { -1.0 }
  let sheet = self.surface_radius(rule)
  let rho = sheet - sign * depth
  let (sin, cos) = @det.sin_cos(phi)
  v2(sign * (sheet - rho * cos), rho * sin - self.setback(rule))
}

///|
fn lifted(p : @values.Vec2, z : Double) -> @values.Vec3 {
  p.with_z(z)
}

///|
/// Where each panel's chart lies in space, folded. None is left out: every panel hangs by its
/// bends from panel 0 or from the first of another piece.
fn Sheet::places(self : Sheet) -> Array[@geom.Rigid3] raise SheetError {
  self.spread([(0, self.place), ..self.roots], (from, j, forward) => {
    let b_in_a = match j.kind {
      Bent(bend) => step_across(j, bend, self.rule)
      RunsOn(_, b_in_a) => b_in_a
      Ripped(_) => raise Broken("a panel hanging from a rip")
    }
    let step = if forward { b_in_a } else { b_in_a.inverse() }
    step.then(from)
  })
}

///|
/// Whether a panel's place comes before another's, by x, y and z, nought with a minus sign before
/// nought without (`total_cmp`): of panels with as much material the flat lies in the first.
fn lies_lower(a : @values.Vec3, b : @values.Vec3) -> Bool {
  let before = (a : Double, b : Double) => {
    if a == 0.0 && b == 0.0 {
      (1.0 / b < 0.0).compare(1.0 / a < 0.0)
    } else {
      a.compare(b)
    }
  }
  let x = before(a.x, b.x)
  let y = before(a.y, b.y)
  x < 0 || (x == 0 && (y < 0 || (y == 0 && before(a.z, b.z) < 0)))
}

///|
/// Where the chart of the panel the flat is laid out from lies in it.
fn Sheet::laid_place(self : Sheet) -> @geom.Rigid3 raise SheetError {
  match self.flat_place {
    Some(p) => p
    None => at(self.places(), self.laid)
  }
}

///|
/// Where the flat laid out at `places` lies in the plane of `laid_place`. The panel it is laid out
/// from decides: of those that lie in that plane with their surface the same way, the one with the
/// most material, then the first by name (`flat_anchors`, `develop`).
fn Sheet::flat_frame(
  self : Sheet,
  places : Array[@geom.Rigid2],
) -> @geom.Rigid2 raise SheetError {
  let own = at(places, self.laid).inverse()
  let piece = self.pieces_of()
  let back = self.laid_place().inverse()
  let reach = self.panels.fold(init=1.0, (r, p) => fmax(r, size_of(p.region)))
  let level = []
  for k, place in self.places() {
    if at(piece, k) == at(piece, self.laid) &&
      at(self.panels, k).placed &&
      at(self.panels, k).wound is None {
      let m = place.then(back)
      if m.z.dist(@values.vec3_z) <= 1.0e-9 && m.shift.z.abs() <= 1.0e-9 * reach {
        level.push((k, m))
      }
    }
  }
  guard self.most_material(level.map(x => x.0)) is Some(start) &&
    level.iter().find_first(x => x.0 == start) is Some((_, m)) &&
    v2(m.x.x, m.x.y).unit2() is Some(turn) else {
    return own
  }
  if start == self.laid && self.flat_place is None {
    return own
  }
  at(places, start)
  .inverse()
  .then(@geom.Rigid2::along_unit(turn, v2(m.shift.x, m.shift.y)))
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// Where each panel's chart lies in the flat (`develop`), panel 0's where it is in a sheet of one
/// piece. Of several pieces, the one the flat is laid out from keeps its place; one with a flat
/// panel of its own in that plane lies where that panel does; the others lie to the right of
/// those, side by side.
fn Sheet::flat_places(self : Sheet) -> Array[@geom.Rigid2] raise SheetError {
  self.flat_layout().0
}

///|
/// Whether pieces that lie beside the others in the flat may as well lie the other way round: two
/// are as large as each other and drawn differently.
pub fn Sheet::is_order_open(
  self : Sheet,
  drawing : FlatDrawing,
) -> Bool raise SheetError {
  // what is drawn from `span.0` to `span.1` along x, from there
  let drawn = (span : (Double, Double)) => {
    let marks = []
    for r in drawing.regions {
      for e in edges_of(r) {
        for p in [e.start(), e.point_at(0.5)] {
          if p.x >= span.0 - SAME && p.x <= span.1 + SAME {
            marks.push(v2(p.x - span.0, p.y))
          }
        }
      }
    }
    marks
  }
  let (sheet, _) = self.settle()
  sheet.flat_layout().1.any(two => {
    let (a, b) = (drawn(two.0), drawn(two.1))
    a.length() != b.length() || !a.all(p => b.any(q => p.dist2(q) <= 1.0e-6))
  })
}

///|
/// Where each panel lies in the flat, and from where to where along x the pieces beside it lie that
/// are as large as each other, two by two.
fn Sheet::flat_layout(
  self : Sheet,
) -> (Array[@geom.Rigid2], Array[((Double, Double), (Double, Double))]) raise SheetError {
  let firsts = [(0, @geom.rigid2_identity)]
  for r in self.roots {
    firsts.push((r.0, @geom.rigid2_identity))
  }
  let places = self.spread(firsts, (from, j, forward) => {
    let off = match j.kind {
      Bent(bend) => bend.allowance(self.rule) - 2.0 * bend.setback(self.rule)
      RunsOn(_, _) => 0.0
      Ripped(_) => raise Broken("a panel hanging from a rip")
    }
    let to = j.a.origin - j.a.dir.left().scale(off)
    // turn the second anchor's direction onto the first's
    let dir = v2(j.b.dir.dot2(j.a.dir), j.b.dir.cross2(j.a.dir))
    let turn = @geom.Rigid2::along_unit(dir, v2(0.0, 0.0))
    let b_in_a = turn.then_shift(to - turn.vector(j.b.origin))
    let step = if forward { b_in_a } else { b_in_a.inverse() }
    step.then(from)
  })
  let ties = if self.roots.is_empty() {
    []
  } else {
    self.beside_each_other(places)
  }
  (places, ties)
}

///|
/// Of `among`, the panel with the most material, then the first by name.
fn Sheet::most_material(
  self : Sheet,
  among : Array[Int32],
) -> Int32? raise SheetError {
  let mut best : (Double, String, Int32)? = None
  for i in among {
    let p = at(self.panels, i)
    let (area, name) = (p.region.area(), p.name.0 + p.name.1)
    if !(best is Some((a, n, _)) &&
      (a > area || (a == area && !before(name, n)))) {
      best = Some((area, name, i))
    }
  }
  best.map(b => b.2)
}

///|
/// The area of the largest panel or roll of the piece whose first panel is `first`.
fn Sheet::largest_of(
  self : Sheet,
  piece : Array[Int32],
  first : Int32,
) -> Double raise SheetError {
  let mut most = match self.most_rolled(piece, [first]) {
    Some((area, _, _, _)) => area
    None => 0.0
  }
  for k, p in piece {
    if p == first {
      most = fmax(most, at(self.panels, k).region.area())
    }
  }
  most
}

///|
/// Of the rolls among the pieces `among`, each by its first panel, the one with the most material,
/// then the first by name: its area, its name and its joint.
fn Sheet::most_rolled(
  self : Sheet,
  piece : Array[Int32],
  among : Array[Int32],
) -> (Double, String, Joint, Roll)? raise SheetError {
  let mut best : (Double, String, Joint, Roll)? = None
  for j in self.joints {
    guard j.kind is Bent({ roll: Some(roll), .. } as bend) else { continue }
    if !among.contains(at(piece, j.a.panel)) {
      continue
    }
    let (area, name) = (
      bend.allowance(self.rule) * bend.length,
      roll.name.0 + roll.name.1,
    )
    if !(best is Some((a, n, _, _)) &&
      (a > area || (a == area && !before(name, n)))) {
      best = Some((area, name, j, roll))
    }
  }
  best
}

///|
/// Which piece of the sheet each panel is in: the first panel of that piece.
fn Sheet::pieces_of(self : Sheet) -> Array[Int32] raise SheetError {
  self.spread([(0, 0), ..self.roots.map(r => (r.0, r.0))], (from, _, _) => from)
}

///|
/// Moves the pieces of a sheet of several, each laid out from its own first panel, to where they
/// lie in the flat, and tells where along x those lie that are as large as each other, two by two.
fn Sheet::beside_each_other(
  self : Sheet,
  places : Array[@geom.Rigid2],
) -> Array[((Double, Double), (Double, Double))] raise SheetError {
  let piece = self.pieces_of()
  let folded = self.places()
  let back = self.laid_place().inverse()
  let frame = self.flat_frame(places).inverse()
  let reach = self.panels.fold(init=1.0, (r, p) => fmax(r, size_of(p.region)))
  // Lays the piece of panel `i` so that `i` lies at `to` in the frame of the panel laid first.
  let lay = (i : Int32, to : @geom.Rigid2) => {
    let by = at(places, i).inverse().then(to).then(frame)
    for k, p in piece {
      if p == at(piece, i) {
        put(places, k, at(places, k).then(by))
      }
    }
  }
  let box_in_frame = (first : Int32) => {
    let corners = []
    for k, p in piece {
      if p == first {
        let to = at(places, k).then(frame.inverse())
        let r = carried(to, at(self.panels, k).region)
        for s in r.outer.segs {
          let (lo, hi) = seg_box(s)
          corners.push(lo)
          corners.push(hi)
        }
      }
    }
    box_of(corners)
  }
  let held = [at(piece, self.laid)]
  let (lo, hi) = box_in_frame(held[0])
  let mut lo = lo
  let mut hi = hi
  let rest = []
  for first in [0, ..self.roots.map(r => r.0)] {
    if first == held[0] {
      continue
    }
    let anchored = []
    for k, p in piece {
      if p == first &&
        at(self.panels, k).placed &&
        at(self.panels, k).wound is None {
        let m = at(folded, k).then(back)
        if m.z.dist(@values.vec3_z) <= 1.0e-9 &&
          m.shift.z.abs() <= 1.0e-9 * reach {
          anchored.push(k)
        }
      }
    }
    match self.most_material(anchored) {
      Some(k) => {
        let m = at(folded, k).then(back)
        guard v2(m.x.x, m.x.y).unit2() is Some(turn) else {
          raise Broken("a panel in the flat's plane with no way")
        }
        lay(k, @geom.Rigid2::along_unit(turn, v2(m.shift.x, m.shift.y)))
        let (l, h) = box_in_frame(first)
        lo = v2(fmin(lo.x, l.x), fmin(lo.y, l.y))
        hi = v2(fmax(hi.x, h.x), fmax(hi.y, h.y))
      }
      None => rest.push(first)
    }
  }
  let gap = fmax(10.0 * self.rule.thickness, 5.0)
  let mut x = hi.x + gap
  let ties = []
  let spans : Map[Int32, (Double, Double)] = Map([])
  while !rest.is_empty() {
    let left = []
    for k, p in piece {
      if rest.contains(p) {
        left.push(k)
      }
    }
    guard self.most_material(left) is Some(k) else { break }
    let panel = at(self.panels, k)
    // from a roll the piece is laid out with the roll's axis along x
    let (k, most, to) = match self.most_rolled(piece, rest) {
      Some((area, name, j, roll)) if area > panel.region.area() ||
        (
          area == panel.region.area() &&
          before(name, panel.name.0 + panel.name.1)
        ) => {
        let way = if roll.along { j.a.dir } else { -j.a.dir }
        (
          j.a.panel,
          area,
          @geom.Rigid2::along_unit(v2(way.x, -way.y), v2(0.0, 0.0)),
        )
      }
      _ => (k, panel.region.area(), @geom.rigid2_identity)
    }
    let first = at(piece, k)
    for other in rest {
      if other != first && most - self.largest_of(piece, other) <= 1.0e-9 * most {
        ties.push((first, other))
      }
    }
    lay(k, to)
    let (l, h) = box_in_frame(first)
    lay(k, to.then_shift(v2(x - l.x, lo.y - l.y)))
    spans[first] = (x, x + h.x - l.x)
    x += h.x - l.x + gap
    rest.retain(p => p != first)
  }
  let out = []
  for two in ties {
    if (spans.get(two.0), spans.get(two.1)) is (Some(a), Some(b)) {
      out.push((a, b))
    }
  }
  out
}

///|
fn[P] Sheet::spread(
  self : Sheet,
  firsts : Array[(Int32, P)],
  next : (P, Joint, Bool) -> P raise SheetError,
) -> Array[P] raise SheetError {
  let found : Array[P?] = self.panels.map(_ => None)
  guard !found.is_empty() else { raise Broken("a sheet of no panels") }
  let queue = []
  for f in firsts {
    put(found, f.0, Some(f.1))
    queue.push(f.0)
  }
  let mut head = 0
  while head < queue.length() {
    let i = at(queue, head)
    head += 1
    guard at(found, i) is Some(from) else { continue }
    for j in self.joints {
      guard j.kind is (Bent(_) | RunsOn(_, _)) else { continue }
      let (other, forward) = if j.a.panel == i {
        (j.b.panel, true)
      } else if j.b.panel == i {
        (j.a.panel, false)
      } else {
        continue
      }
      if at(found, other) is None {
        put(found, other, Some(next(from, j, forward)))
        queue.push(other)
      }
    }
  }
  found.map(p => {
    match p {
      Some(p) => p
      None => raise Broken("a panel joined to none")
    }
  })
}

///|
/// `p` of a chart, `depth` into the sheet, in space.
fn placed(
  place : @geom.Rigid3,
  p : @values.Vec2,
  depth : Double,
) -> @values.Vec3 {
  place.point(lifted(p, depth))
}

///|
/// The way `d` of a chart, in space.
fn placed_way(place : @geom.Rigid3, d : @values.Vec2) -> @values.Vec3 {
  place.vector(lifted(d, 0.0))
}

///|
fn Sheet::bend(self : Sheet, j : Int32) -> (Joint, Bend)? {
  match self.joints.get(j) {
    Some({ kind: Bent(b), .. } as joint) => Some((joint, b))
    _ => None
  }
}

///|
fn Sheet::set_region(
  self : Sheet,
  i : Int32,
  region : @values.Region2,
) -> Unit raise SheetError {
  put(self.panels, i, { ..at(self.panels, i), region, })
}
