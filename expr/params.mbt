///|
/// One parameter to evaluate: name, expression and unit (`mm`, `in`, `deg`,
/// empty…).
#derive(Eq, Debug)
pub(all) struct ParamDef {
  name : String
  expr : String
  unit : String
}

///|
/// A parameter being worked out: the parameters its expression reads, how many
/// of them were taken up, the one being read, and the values of the ones read.
priv struct Open {
  def : ParamDef
  reads : Array[String]
  mut taken : Int32
  mut reading : String
  values : Map[String, Value]
}

///|
/// Evaluate all parameters in dependency order: values (mm, rad, g, unit-less…)
/// and errors by name, both in name order. Circular references are reported with
/// their path (`a → b → a`). `doc_len` is the document's length unit in mm
/// (bare numbers of unit-less-unit parameters next to lengths). `driven` has
/// read-only values worked out before (such as solved driven sketch
/// dimensions), and `unavailable` the errors of names the parameters may read
/// (such as forward or self-referenced driven dimensions): both are part of the
/// result, and a parameter of such a name is not evaluated.
pub fn eval_params(
  params : ArrayView[ParamDef],
  doc_len : Double,
  driven~ : Map[String, Value] = Map([]),
  unavailable~ : Map[String, String] = Map([]),
) -> (Map[String, Value], Map[String, String]) {
  let done = driven.copy()
  let errors = unavailable.copy()
  let index : Map[String, ParamDef] = Map([])
  for p in params {
    index[p.name] = p
  }
  // The parameters being worked out, each read by the one before it, and each
  // one's place in that list by its name. A list rather than calls of a
  // function, so a chain of parameters can be as long as the design holds
  // whichever end of it is listed first.
  let open : Array[Open] = []
  let place : Map[String, Int32] = Map([])
  let start = (def : ParamDef) => {
    place[def.name] = open.length()
    open.push({
      def,
      reads: references(def.expr),
      taken: 0,
      reading: "",
      values: Map([]),
    })
  }
  for p in params {
    if done.contains(p.name) || errors.contains(p.name) {
      continue
    }
    guard index.get(p.name) is Some(first) else { continue }
    start(first)
    // What the parameter that the last of `open` reads came to, once it is
    // known.
    let mut read : Result[Value, ExprError]? = None
    while open.last() is Some(top) {
      let name = top.def.name
      match read {
        Some(Ok(v)) => top.values[top.reading] = v
        // What it reads has an error, so it has that error too.
        Some(Err(e)) => {
          errors[name] = e.message()
          place.remove(name)
          ignore(open.pop())
          continue
        }
        None => ()
      }
      read = None
      guard top.reads.get(top.taken) is Some(next) else {
        let lookup = name => known_parameter(top.values, name)
        let result = try eval_def(top.def, lookup, doc_len) catch {
          e => {
            errors[name] = e.message()
            Err(e)
          }
        } noraise {
          v => {
            done[name] = v
            Ok(v)
          }
        }
        place.remove(name)
        ignore(open.pop())
        read = Some(result)
        continue
      }
      top.taken += 1
      top.reading = next
      if done.get(next) is Some(v) {
        read = Some(Ok(v))
      } else if errors.get(next) is Some(e) {
        let message = "`\{next}` has an error: \{quoted_error(e)}"
        read = Some(Err(ExprError(message)))
      } else if place.get(next) is Some(at) {
        // It is being worked out itself, at this place of the list: a loop.
        read = Some(Err(circular(open[at:].map(o => o.def.name))))
      } else if index.get(next) is Some(def) {
        start(def)
      } else {
        read = Some(Err(ExprError("unknown parameter `\{next}`")))
      }
    }
  }
  (in_name_order(done), in_name_order(errors))
}

///|
/// The map with its entries in the code point order of their keys: a map
/// iterates in the order its keys were added.
fn[V] in_name_order(map : Map[String, V]) -> Map[String, V] {
  let entries = map.to_array()
  entries.sort_by((a, b) => compare_code_points(a.0, b.0))
  Map(entries)
}

///|
/// Most parameters that one parameter's error quotes
/// (`` `a` has an error: `b` has an error: … ``).
const MAX_QUOTED : Int32 = 8

///|
/// The error `e` of a parameter, as the error of a parameter that reads it
/// quotes it (`` `a` has an error: e ``). `e` may quote the error of what its
/// own parameter reads, and so on down a chain of parameters. Quoted whole each
/// time, the errors of a chain behind one parameter with an error grow with the
/// square of its length. So an error quotes at most [`MAX_QUOTED`] parameters:
/// the nearest ones, `…` for the ones left out, and the last one with its
/// error, which is the one to fix.
fn quoted_error(e : String) -> String {
  let quote = "` has an error: "
  let left_out = "… "
  // Where each parameter that `e` quotes starts in it, nearest first, and where
  // they end.
  let starts : Array[Int32] = []
  let mut at = 0
  while starts.length() <= MAX_QUOTED &&
        e[at:].strip_prefix("`") is Some(name) &&
        name.find(quote) is Some(end) &&
        !name[:end].contains("`") {
    starts.push(at)
    at += 1 + end + quote.length()
  }
  let rest = e[at:]
  // The nearest ones that stay: one place is the quoting parameter's, one the
  // last one's.
  let keep = MAX_QUOTED - 2
  let nearest = e[:starts.get(keep).unwrap_or(at)]
  if rest.has_prefix(left_out) {
    if starts.length() > keep {
      return "\{nearest}\{rest}"
    }
  } else if starts.length() >= MAX_QUOTED && starts.last() is Some(last) {
    return "\{nearest}\{left_out}\{e[last:]}"
  }
  e
}

///|
/// Most parameters of a loop that its error names one by one (`a → b → a`).
const MAX_NAMED : Int32 = 513

///|
/// The error of a loop of parameters: each of `names` reads the next, and the
/// last reads the first.
fn circular(names : Array[String]) -> ExprError {
  let first = names.get(0).unwrap_or("")
  // Every parameter of a loop keeps this message, so a longer loop names only
  // its start: named whole, the messages of a loop of n parameters would hold
  // n² names.
  let count = names.length()
  let path = if count > MAX_NAMED {
    "\{names[:3].join(" → ")} → … → \{first} (\{count} parameters)"
  } else {
    "\{names.join(" → ")} → \{first}"
  }
  ExprError("circular reference: \{path}")
}

///|
/// One parameter's value: its expression in its unit, with the values of the
/// parameters it refers to from `lookup`.
pub fn eval_def(
  p : ParamDef,
  lookup : (String) -> Value raise ExprError,
  doc_len : Double,
) -> Value raise ExprError {
  let kind = Kind::from_unit(p.unit)
  let defaults = Defaults::for_unit(p.unit, doc_len)
  let x = eval_with(p.expr, lookup, defaults~).to_kind(kind, defaults~)
  Value::of_kind(kind, x)
}

///|
/// Dependency edges between parameters: (parameter, parameter it references).
pub fn param_edges(params : ArrayView[ParamDef]) -> Array[(String, String)] {
  let out = []
  for p in params {
    for name in references(p.expr) {
      out.push((p.name, name))
    }
  }
  out
}
