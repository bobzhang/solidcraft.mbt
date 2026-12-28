// Where the planes of a section stack are and how high its slabs. Ported from the functions of the
// same names in `crates/engine/src/cmd/mesh.rs`.

///|
/// How far inside the body the first and last planes stay: one on a flat end cuts all triangles
/// of that end, which has no section.
const STACK_EDGE : Double = 1.0e-3

///|
/// A last plane this close to the end, or closer than a tenth of the spacing, moves onto it.
const STACK_HAIR : Double = 0.01

///|
/// A slab thinner than this at the end is not made.
const THINNEST_SLAB : Double = 0.01

///|
/// Planes closer than this are one.
const SAME : Double = 1.0e-9

///|
/// The planes' distances along the normal: `from` and `to`, either way round, kept inside the
/// body's `reach`, and every `step` from the lower one between them.
fn stack_offsets(
  from : Double,
  to : Double,
  step : Double,
  reach : (Double, Double),
  most : Int32,
  show : (Double) -> String raise Refused,
) -> Array[Double] raise Refused {
  let (low, high) = reach
  if ![from, to, step, low, high].all(v => v.is_finite()) {
    refuse("the stack's numbers must be finite")
  }
  if step <= 0.0 {
    refuse("`spacing` must be more than 0")
  }
  let inner_low = low + STACK_EDGE
  let inner_high = high - STACK_EDGE
  if inner_high < inner_low {
    refuse(
      "the body is only \{show(high - low)} thick along the plane's normal: there is nothing to cut",
    )
  }
  let (first, last) = if from <= to { (from, to) } else { (to, from) }
  if last < low || first > high {
    refuse(
      "`from` and `to` (\{show(first)} to \{show(last)}) lie outside the mesh body, which reaches from \{show(low)} to \{show(high)} along the plane's normal",
    )
  }
  let keep = (v : Double) => Double::min(Double::max(v, inner_low), inner_high)
  let (lo, hi) = (keep(first), keep(last))
  let hair = Double::min(STACK_HAIR, step / 10.0)
  if hi - lo <= SAME || hi - lo < hair {
    return [lo]
  }
  let multiples = ((hi - lo) / step + SAME).floor()
  let too_many = (n : Double) => {
    let advice = if most > 1 {
      let fits = ((hi - lo) / (most.to_double() - 1.0) * 1000.0).ceil() / 1000.0
      "a spacing of at least \{show(fits)} fits"
    } else {
      "give `from` and `to` the same value for one section"
    }
    let count = if n < 1.0e15 { @dxf.fixed(n, 0) } else { "too many" }
    refuse(
      "\{count} sections from \{show(lo)} to \{show(hi)} every \{show(step)} are more than `max_sections` (\{most}): \{advice}",
    )
  }
  // Counted before any is made, for a tiny spacing.
  if !(multiples + 1.0 <= most.to_double()) {
    too_many(multiples + 1.0)
  }
  let n = multiples.to_int()
  let out = Array::makei(n + 1, k => lo + k.to_double() * step)
  let gap = hi - out[n]
  if gap > SAME {
    if n > 0 && gap < hair {
      out[n] = hi
    } else {
      out.push(hi)
    }
  }
  if out.length() > most {
    too_many(out.length().to_double())
  }
  out
}

///|
/// How far each section is extruded, for planes at `ats` every `step` and a body that ends at
/// `far`: to the next plane, the last one by `step` but not past `far`. Where the end plane comes
/// less than half a step after the one before it, that one's slab runs on to the end and the last
/// section is only drawn.
fn stack_extrudes(
  ats : ArrayView[Double],
  step : Double,
  far : Double,
) -> Array[Double?] {
  let n = ats.length()
  let out : Array[Double?] = Array::make(n, None)
  if n < 2 {
    return out
  }
  for i in 0..<(n - 1) {
    out[i] = Some(ats[i + 1] - ats[i])
  }
  let mut last = Some(Double::max(Double::min(far - ats[n - 1], step), 0.0))
  if n > 2 &&
    out[n - 2] is Some(before) &&
    last is Some(end) &&
    before < 0.5 * step {
    out[n - 2] = Some(before + end)
    last = None
  }
  if last is Some(d) && d < THINNEST_SLAB {
    last = None
  }
  out[n - 1] = last
  out
}

///|
/// A length in mm with at most three decimals.
fn mm(v : Double) -> String {
  shortened(@dxf.fixed(v, 3))
}

///|
/// Digits without the zeros at the end.
fn shortened(text : String) -> String {
  let text = if text.contains(".") {
    text.trim_end(chars="0").trim_end(chars=".").to_owned()
  } else {
    text
  }
  if text == "-0" {
    "0"
  } else {
    text
  }
}

///|
/// A length in mm written in the unit `unit` of a design, to the micrometre: `1 in` for 25.4.
fn in_unit(v : Double, unit : String) -> String {
  let unit = unit.trim().to_owned()
  match @expr.unit_info(unit) {
    Some((Length, scale)) if unit != "mm" && scale.is_finite() && scale > 0.0 => {
      let decimals = (6.0 + @det.log10(scale)).ceil()
      let decimals = Double::min(Double::max(decimals, 0.0), 18.0).to_int()
      "\{shortened(@dxf.fixed(v / scale, decimals))} \{unit}"
    }
    _ => "\{mm(v)} mm"
  }
}
