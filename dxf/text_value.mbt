// Ported from crates/io/src/dxf/text_value.rs: the text that an MTEXT's value stands for,
// without its formatting codes.

///|
/// The value has a code that isn't known, or that isn't whole.
priv suberror Unread

///|
/// The four hexadecimal digits after `\U`.
fn cif(chars : Iter[Char]) -> Char raise Unread {
  guard chars.next() is Some('+') else { raise Unread }
  let mut code = 0
  for _ in 0..<4 {
    let digit = match chars.next() {
      Some('0'..<='9' as c) => c.to_int() - '0'.to_int()
      Some('a'..<='f' as c) => c.to_int() - 'a'.to_int() + 10
      Some('A'..<='F' as c) => c.to_int() - 'A'.to_int() + 10
      _ => raise Unread
    }
    code = code * 16 + digit
  }
  guard code.to_char() is Some(c) && !c.is_control() else { raise Unread }
  c
}

///|
/// MTEXT read as the text it formats, or `None` where that can't be told.
fn mtext(value : String) -> String? {
  try {
    let out = StringBuilder()
    let chars = value.iter()
    let mut held : Char? = None
    let next = () => {
      match held {
        Some(_) => {
          let c = held
          held = None
          c
        }
        None => chars.next()
      }
    }
    let text = (c : Char) => {
      if c.is_control() {
        raise Unread
      }
      out.write_char(c)
    }
    while next() is Some(c) {
      match c {
        '\\' =>
          match next() {
            Some('U') => out.write_char(cif(chars))
            Some('\\' | '{' | '}' as c) => out.write_char(c)
            Some('P' | 'N') => out.write_char('\n')
            Some('~') => out.write_char('\u{a0}')
            Some('L' | 'l' | 'O' | 'o' | 'K' | 'k') => ()
            Some('f' | 'F' | 'H' | 'C' | 'c' | 'Q' | 'W' | 'T' | 'A' | 'p') =>
              // The code runs to its semicolon.
              while true {
                match chars.next() {
                  Some(';') => break
                  Some(c) if !c.is_control() => ()
                  _ => raise Unread
                }
              }
            Some('S') => {
              // One text over another: the first divider parts them.
              let mut divided = false
              while true {
                match chars.next() {
                  Some(';') => break
                  Some('^' | '/' | '#') if !divided => {
                    divided = true
                    out.write_char('/')
                  }
                  Some('\\') => {
                    guard chars.next() is Some(c) else { raise Unread }
                    text(c)
                  }
                  Some(c) => text(c)
                  None => raise Unread
                }
              }
            }
            _ => raise Unread
          }
        '%' =>
          match next() {
            Some('%') =>
              out.write_char(
                match chars.next() {
                  Some('d') => '°'
                  Some('p') => '±'
                  Some('c') => '\u{2205}'
                  _ => raise Unread
                },
              )
            other => {
              out.write_char('%')
              held = other
            }
          }
        // A group of formatting ends with its brace, its text stays.
        '{' | '}' => ()
        c => text(c)
      }
    }
    Some(out.to_string())
  } catch {
    Unread => None
  }
}
