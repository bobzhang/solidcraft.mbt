// The hem: an edge folded back flat on its sheet. Ported from `add_hem_on` and
// `bend_setbacks_at_ends` of crates/doc/src/sheet_surface_features.rs and `SheetHem` of
// crates/doc/src/eval_more.rs.

///|
pub const HEM_STOPS_AT_BEND : String = "stops where the bend beside it starts: a hem can't follow a bend"

///|
/// How far the contour's bends across an edge's ends set its flat back.
fn Sheet::contour_setbacks(
  self : Sheet,
  e : FreeEdge,
) -> (Double, Double) raise SheetError {
  let mut back = (0.0, 0.0)
  for j in self.joints {
    guard j.kind is Bent(bend) &&
      bend.datum is Sharp &&
      at(self.panels, j.a.panel).made is Lined &&
      at(self.panels, j.b.panel).made is Lined &&
      at(self.panels, j.a.panel).name.0 == at(self.panels, j.b.panel).name.0 else {
      continue
    }
    for an in [j.a, j.b] {
      let on = (p : @values.Vec2) => {
        from_stretch(p, an.origin, an.point(bend.length)) <= 1.0e-6
      }
      if an.panel == e.panel && on(e.a) != on(e.b) {
        let s = bend.setback(self.rule)
        back = if on(e.a) {
          (fmax(back.0, s), back.1)
        } else {
          (back.0, fmax(back.1, s))
        }
        break
      }
    }
  }
  back
}

///|
/// Hems on the free edges at `edges`, `length` long from the fold's outside, the leg `gap` off the
/// sheet (the rule's hem gap where none is given).
pub fn Sheet::hem(
  self : Sheet,
  edges : Array[@values.Vec3],
  length~ : Double,
  gap? : Double,
  flip~ : Bool = false,
  feature~ : String,
) -> Made raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before adding hems")
  }
  guard !edges.is_empty() else { raise Broken("a hem on no edge") }
  let gap = gap.unwrap_or(self.rule.hem_gap)
  let t = self.rule.thickness
  let sheet = self.copy()
  let found = []
  for p in edges {
    guard self.free_edge_at(p) is Some(e) else { raise Refused(no_edge(p)) }
    let e = self.edge_left(e, p)
    found.push((e, p))
  }
  let notes = []
  for x in found {
    let (e, p) = x
    let back = sheet.contour_setbacks(e)
    if fmax(back.0, back.1) > 1.0e-9 {
      notes.push(
        "the hem on the edge at \{spot(p)} \{HEM_STOPS_AT_BEND} (\{decimals(fmax(back.0, back.1), 3)} mm short of the edge's end)",
      )
    }
    guard gap.is_finite() else { raise Refused("the hem gap is not finite") }
    guard length.is_finite() else {
      raise Refused("the hem length is not finite")
    }
    guard gap >= 0.0 else { raise Refused("the hem gap must not be negative") }
    guard gap > 0.0 else {
      raise Refused(
        "the hem gap must be more than 0: the hem's bend keeps an inside radius of half the gap, and no material bends to a knife edge",
      )
    }
    let radius = gap / 2.0
    let leg = length - (radius + t)
    guard leg >= 0.0 else { raise Refused("the hem is shorter than its bend") }
    guard leg > 1.0e-9 else { raise NotCovered("a hem that is all bend") }
    let (_, _, hole) = edge_loop(at(sheet.panels, e.panel).region, e.a, e.b)
    guard !hole else { raise NotCovered("a hem on the edge of a hole") }
    let whole = e.a.dist2(e.b)
    let len = whole - back.0 - back.1
    guard len > 1.0e-9 else {
      raise Refused(
        "this edge, \{decimals(whole, 3)} mm long, lies within the bends at its ends: a hem stops where a bend starts and can't follow it",
      )
    }
    let d = way2(e.a, e.b)
    let n = sheet.panels.length()
    let j = sheet.joints.length()
    let rim = self.rim_name(e)
    sheet.panels.push({
      name: (feature + ":", rim),
      region: polygon([v2(0.0, 0.0), v2(0.0, -leg), v2(len, -leg), v2(len, 0.0)]),
      made: ByBend,
      placed: false,
      wound: None,
    })
    sheet.joints.push({
      a: { panel: e.panel, origin: e.a + d.scale(back.0), dir: d, },
      b: { panel: n, origin: v2(0.0, 0.0), dir: v2(1.0, 0.0), },
      kind: Bent({
        angle: PI,
        radius,
        toward: e.far_face == flip,
        datum: AtTangents,
        length: len,
        near: (0.0, len),
        far: (0.0, len),
        relief: (Bare, Bare),
        k_factor: None,
        roll: None,
        keeps: [],
      }),
    })
    ignore(sheet.close_corners(j))
  }
  sheet.built_whole(feature, notes)
}
