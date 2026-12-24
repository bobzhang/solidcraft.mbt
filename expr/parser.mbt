///|
/// How deep an expression may nest.
const MAX_DEPTH : Int32 = 64

///|
/// The most arguments a call may have.
const MAX_ARGS : Int32 = 64

///|
/// Reads and evaluates in one pass. Every unbounded recursion goes through
/// [`Parser::enter`], so no input can exhaust the stack.
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int32
  lookup : (String) -> Value raise ExprError
  /// The coordinates of points a name with dots reads (`p1.x`), when the
  /// expression may read them (a sketch point's expression may; a parameter's
  /// may not).
  members : ((String, String) -> Value raise ExprError)?
  mut depth : Int32
  defaults : Defaults
}

///|
fn Parser::tok(self : Parser, i : Int32) -> Tok? {
  match self.tokens.get(i) {
    Some(token) => Some(token.tok)
    None => None
  }
}

///|
fn Parser::peek(self : Parser) -> Tok? {
  self.tok(self.pos)
}

///|
fn Parser::next(self : Parser) -> Tok? {
  let tok = self.peek()
  self.pos += 1
  tok
}

///|
fn Parser::enter(self : Parser) -> Unit raise ExprError {
  self.depth += 1
  if self.depth > MAX_DEPTH {
    raise ExprError("expression nested too deeply")
  }
}

///|
fn Parser::expr(self : Parser) -> Value raise ExprError {
  self.enter()
  let mut a = self.term()
  while self.peek() is Some(Op('+' | '-' as c)) {
    self.pos += 1
    let b = self.term()
    a = add(a, b, self.defaults, sub=c == '-')
  }
  self.depth -= 1
  a
}

///|
fn Parser::term(self : Parser) -> Value raise ExprError {
  let mut a = self.operand(true)
  while true {
    match self.peek() {
      Some(Op('*')) => {
        self.pos += 1
        a = mul(a, self.operand(true))
      }
      Some(Op('/')) => {
        self.pos += 1
        a = div(a, self.operand(true))
      }
      Some(Op('%')) => {
        self.pos += 1
        a = modulo(a, self.operand(true), self.defaults)
      }
      // Juxtaposition: `10 mm`, `2 width`.
      Some(Id(_) | Num(_) | Op('(')) => a = mul(a, self.operand(true))
      _ => break
    }
  }
  a
}

///|
/// A signed operand. `glue`: a number takes the unit written after it (not in
/// an exponent).
fn Parser::operand(self : Parser, glue : Bool) -> Value raise ExprError {
  guard self.peek() is Some(Op('-' | '+' as sign)) else {
    return self.power(glue)
  }
  self.pos += 1
  self.enter()
  let v = self.operand(glue)
  self.depth -= 1
  if sign == '-' {
    { ..v, v: -v.v, }
  } else {
    v
  }
}

///|
fn Parser::power(self : Parser, glue : Bool) -> Value raise ExprError {
  let number = self.peek() is Some(Num(_))
  let at = self.pos
  let mut base = self.atom()
  // A number and the unit after it are one quantity, bound tighter than `*` and
  // `/`: `10 mm / 2 mm` is 5, not (10 mm / 2) mm = 5 mm². The unit keeps its
  // own power (`3 mm^2`). A name that is not a unit (`2 width`) stays an
  // ordinary product.
  if glue && number {
    // A fraction of two numbers before a unit is one value, as sizes are
    // written: `1/2"` and `1/2 in` are half an inch (as the mixed number
    // `2 1/8"` is one value). After a division only written closed up:
    // `1 in / 1/2 in` is 2, but `width / 10 / 2 mm` is (width / 10) / 2 mm.
    if self.peek() is Some(Op('/')) &&
      self.tok(self.pos + 1) is Some(Num(d)) &&
      self.unit_at(self.pos + 2) &&
      (!self.after_division(at) || self.closed_up(at, self.pos + 1)) {
      self.pos += 2
      base = div(base, Value::num(d))
    }
    if self.unit_at(self.pos) {
      let feet = self.peek() is Some(Id(id)) && is_length_unit(id, FOOT_MM)
      let unit = self.power(false)
      let whole = mul(base, unit)
      return if feet { self.with_inches(whole) } else { whole }
    }
  }
  if self.peek() is Some(Op('^')) {
    self.pos += 1
    self.enter()
    // The exponent is a plain number: `2^3 mm` stays 8 mm.
    let e = self.operand(false)
    self.depth -= 1
    return pow(base, e)
  }
  base
}

///|
/// Feet written with inches after them (`5' 3"`, `5 ft 3 1/2 in`) are one
/// length, as sizes are said: 5 ft and 3 in, not their product. Anything else
/// after the feet is left to the caller.
fn Parser::with_inches(self : Parser, feet : Value) -> Value raise ExprError {
  let start = self.pos
  if feet.len != 1 || feet.ang != 0 || !(self.tok(start) is Some(Num(_))) {
    return feet
  }
  let fraction = self.tok(start + 1) is Some(Op('/')) &&
    self.tok(start + 2) is Some(Num(_))
  let unit = start + (if fraction { 3 } else { 1 })
  guard self.tok(unit) is Some(Id(id)) && is_length_unit(id, INCH_MM) else {
    return feet
  }
  let inches = self.power(true)
  if inches.len != 1 || inches.ang != 0 {
    // `3 in^2` and the like: not inches to add.
    self.pos = start
    return feet
  }
  { ..feet, v: feet.v + inches.v, }
}

///|
/// Whether the operand starting at token `i` is divided by: a `/` before it,
/// past any signs.
fn Parser::after_division(self : Parser, i : Int32) -> Bool {
  let mut k = i - 1
  while self.tok(k) is Some(Op('+' | '-')) {
    k -= 1
  }
  self.tok(k) is Some(Op('/'))
}

///|
/// Whether tokens `a` to `b` are written without spaces between them.
fn Parser::closed_up(self : Parser, a : Int32, b : Int32) -> Bool {
  for i in a..<b {
    guard self.tokens.get(i) is Some(x) &&
      self.tokens.get(i + 1) is Some(y) &&
      x.end == y.start else {
      return false
    }
  }
  true
}

///|
/// Whether the token at `i` is a unit name, not called as a function.
fn Parser::unit_at(self : Parser, i : Int32) -> Bool {
  self.tok(i) is Some(Id(id)) && is_unit(id) && !is_call(self.tokens, i)
}

///|
fn Parser::atom(self : Parser) -> Value raise ExprError {
  match self.next() {
    Some(Num(v)) => Value::num(v)
    Some(Op('(')) => {
      let v = self.expr()
      guard self.next() is Some(Op(')')) else { raise ExprError("missing `)`") }
      v
    }
    Some(Id(id)) =>
      match self.peek() {
        Some(Op('(')) => {
          self.pos += 1
          let args = self.arguments(id)
          call(id, args, self.defaults)
        }
        // A name with dots: the coordinate of a point (`p1.x`). It is read as
        // that whatever the name is, so a point named `pi` is read like any
        // other.
        Some(Op('.')) => self.coordinate(id)
        _ if is_constant(id) => Value::num(pi)
        _ =>
          match find_unit(id) {
            Some((kind, size)) => Value::of_kind(kind, size)
            None => (self.lookup)(id)
          }
      }
    Some(Op(c)) => raise ExprError("unexpected `\{c}`")
    None => raise ExprError("unexpected end of expression")
  }
}

///|
/// The arguments of a call to `id`, past its closing parenthesis.
fn Parser::arguments(
  self : Parser,
  id : String,
) -> Array[Value] raise ExprError {
  let args = []
  if self.peek() is Some(Op(')')) {
    self.pos += 1
    return args
  }
  while true {
    if args.length() >= MAX_ARGS {
      raise ExprError("too many arguments to `\{id}`")
    }
    args.push(self.expr())
    match self.next() {
      Some(Op(',')) => continue
      Some(Op(')')) => break
      _ => raise ExprError("missing `)` after the arguments of `\{id}`")
    }
  }
  args
}

///|
/// The coordinate of a point: a name with dots (`p1.x`, `l1.start.x`). The name
/// before the last dot is the point; the one after it is the coordinate (`x` or
/// `y`).
fn Parser::coordinate(self : Parser, first : String) -> Value raise ExprError {
  guard self.members is Some(members) else {
    raise ExprError(
      "a point's coordinate is only available in a sketch point's expression",
    )
  }
  let segments = [first]
  while self.peek() is Some(Op('.')) {
    self.pos += 1
    guard self.next() is Some(Id(next)) else {
      raise ExprError("a name with dots names a point's coordinate")
    }
    segments.push(next)
  }
  let last = segments.length() - 1
  members(segments[:last].join("."), segments[last])
}
