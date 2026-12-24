///|
/// 最小 JSON 解析/生成（零依赖），只覆盖报价单需要的子集：
/// 对象、数组、字符串（支持常见转义与 \uXXXX）、整数/小数、true/false/null。
/// 数字保留原始文本，避免浮点误差；金额字段用字符串或数字均可，
/// 统一走 parse_money 的两位小数校验。

///|
#derive(Debug, Eq)
pub(all) enum JsonValue {
  Null
  Bool(Bool)
  Number(String)
  Str(String)
  Arr(Array[JsonValue])
  Obj(Array[(String, JsonValue)])
}

///|
struct Parser {
  chars : Array[Char]
  mut pos : Int
}

///|
fn Parser::peek(self : Parser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn Parser::skip_ws(self : Parser) -> Unit {
  while self.pos < self.chars.length() &&
    (self.chars[self.pos] == ' ' ||
      self.chars[self.pos] == '\n' ||
      self.chars[self.pos] == '\r' ||
      self.chars[self.pos] == '\t') {
    self.pos = self.pos + 1
  }
}

///|
fn Parser::expect(self : Parser, c : Char) -> Result[Unit, String] {
  self.skip_ws()
  match self.peek() {
    Some(x) if x == c => {
      self.pos = self.pos + 1
      Ok(())
    }
    _ => Err("JSON 期望 '" + c.to_string() + "'，位置 " + self.pos.to_string())
  }
}

///|
fn hex_val(c : Char) -> Int? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn Parser::parse_string(self : Parser) -> Result[String, String] {
  match self.expect('"') {
    Err(e) => Err(e)
    Ok(_) => {
      let mut out = ""
      let mut done = false
      let mut err : String? = None
      while !done && err is None {
        match self.peek() {
          None => err = Some("JSON 字符串未闭合")
          Some('"') => {
            self.pos = self.pos + 1
            done = true
          }
          Some('\\') => {
            self.pos = self.pos + 1
            match self.peek() {
              None => err = Some("JSON 转义未闭合")
              Some(e) => {
                self.pos = self.pos + 1
                match e {
                  '"' => out = out + "\""
                  '\\' => out = out + "\\"
                  '/' => out = out + "/"
                  'n' => out = out + "\n"
                  'r' => out = out + "\r"
                  't' => out = out + "\t"
                  'b' => out = out + "\b"
                  'f' => out = out + "\f"
                  'u' => {
                    let mut code = 0
                    let mut ok = true
                    for _ in 0..<4 {
                      match self.peek() {
                        Some(h) =>
                          match hex_val(h) {
                            Some(v) => {
                              code = code * 16 + v
                              self.pos = self.pos + 1
                            }
                            None => ok = false
                          }
                        None => ok = false
                      }
                    }
                    if ok {
                      out = out + code.unsafe_to_char().to_string()
                    } else {
                      err = Some("JSON \\u 转义非法")
                    }
                  }
                  _ => err = Some("JSON 未知转义: \\" + e.to_string())
                }
              }
            }
          }
          Some(c) => {
            out = out + c.to_string()
            self.pos = self.pos + 1
          }
        }
      }
      match err {
        Some(e) => Err(e)
        None => Ok(out)
      }
    }
  }
}

///|
fn Parser::parse_number(self : Parser) -> Result[JsonValue, String] {
  let start = self.pos
  let mut text = ""
  while self.pos < self.chars.length() {
    let c = self.chars[self.pos]
    if is_digit(c) || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E' {
      text = text + c.to_string()
      self.pos = self.pos + 1
    } else {
      break
    }
  }
  if self.pos == start {
    Err("JSON 数字非法，位置 " + start.to_string())
  } else {
    Ok(Number(text))
  }
}

///|
fn Parser::parse_literal(
  self : Parser,
  word : String,
  value : JsonValue,
) -> Result[JsonValue, String] {
  let w = word.to_array()
  let mut ok = true
  for i = 0; i < w.length(); i = i + 1 {
    if self.pos + i >= self.chars.length() || self.chars[self.pos + i] != w[i] {
      ok = false
    }
  }
  if ok {
    self.pos = self.pos + w.length()
    Ok(value)
  } else {
    Err("JSON 字面量非法，位置 " + self.pos.to_string())
  }
}

///|
fn Parser::parse_value(self : Parser) -> Result[JsonValue, String] {
  self.skip_ws()
  match self.peek() {
    None => Err("JSON 意外结束")
    Some('{') => {
      self.pos = self.pos + 1
      let fields : Array[(String, JsonValue)] = []
      self.skip_ws()
      if self.peek() is Some('}') {
        self.pos = self.pos + 1
        return Ok(Obj(fields))
      }
      let mut err : String? = None
      let mut done = false
      while !done && err is None {
        match self.parse_string() {
          Err(e) => err = Some(e)
          Ok(key) =>
            match self.expect(':') {
              Err(e) => err = Some(e)
              Ok(_) =>
                match self.parse_value() {
                  Err(e) => err = Some(e)
                  Ok(v) => {
                    fields.push((key, v))
                    self.skip_ws()
                    match self.peek() {
                      Some(',') => self.pos = self.pos + 1
                      Some('}') => {
                        self.pos = self.pos + 1
                        done = true
                      }
                      _ => err = Some("JSON 对象期望 ',' 或 '}'")
                    }
                  }
                }
            }
        }
      }
      match err {
        Some(e) => Err(e)
        None => Ok(Obj(fields))
      }
    }
    Some('[') => {
      self.pos = self.pos + 1
      let elems : Array[JsonValue] = []
      self.skip_ws()
      if self.peek() is Some(']') {
        self.pos = self.pos + 1
        return Ok(Arr(elems))
      }
      let mut err : String? = None
      let mut done = false
      while !done && err is None {
        match self.parse_value() {
          Err(e) => err = Some(e)
          Ok(v) => {
            elems.push(v)
            self.skip_ws()
            match self.peek() {
              Some(',') => self.pos = self.pos + 1
              Some(']') => {
                self.pos = self.pos + 1
                done = true
              }
              _ => err = Some("JSON 数组期望 ',' 或 ']'")
            }
          }
        }
      }
      match err {
        Some(e) => Err(e)
        None => Ok(Arr(elems))
      }
    }
    Some('"') =>
      match self.parse_string() {
        Ok(s) => Ok(Str(s))
        Err(e) => Err(e)
      }
    Some('t') => self.parse_literal("true", Bool(true))
    Some('f') => self.parse_literal("false", Bool(false))
    Some('n') => self.parse_literal("null", Null)
    Some(_) => self.parse_number()
  }
}

///|
/// 解析 JSON 文本。
pub fn parse_json(text : String) -> Result[JsonValue, String] {
  let p : Parser = { chars: text.to_array(), pos: 0 }
  match p.parse_value() {
    Err(e) => Err(e)
    Ok(v) => {
      p.skip_ws()
      if p.pos != p.chars.length() {
        Err("JSON 尾部有多余字符，位置 " + p.pos.to_string())
      } else {
        Ok(v)
      }
    }
  }
}

///|
fn json_escape(s : String) -> String {
  let mut out = ""
  for c in s.to_array() {
    match c {
      '"' => out = out + "\\\""
      '\\' => out = out + "\\\\"
      '\n' => out = out + "\\n"
      '\r' => out = out + "\\r"
      '\t' => out = out + "\\t"
      _ => out = out + c.to_string()
    }
  }
  out
}

///|
/// 把 JsonValue 序列化为紧凑 JSON 文本。
pub fn stringify_json(v : JsonValue) -> String {
  match v {
    Null => "null"
    Bool(b) => if b { "true" } else { "false" }
    Number(n) => n
    Str(s) => "\"" + json_escape(s) + "\""
    Arr(elems) => {
      let mut out = "["
      for i = 0; i < elems.length(); i = i + 1 {
        if i > 0 {
          out = out + ","
        }
        out = out + stringify_json(elems[i])
      }
      out + "]"
    }
    Obj(fields) => {
      let mut out = "{"
      for i = 0; i < fields.length(); i = i + 1 {
        if i > 0 {
          out = out + ","
        }
        out = out +
          "\"" +
          json_escape(fields[i].0) +
          "\":" +
          stringify_json(fields[i].1)
      }
      out + "}"
    }
  }
}

///|
fn field(obj : JsonValue, key : String) -> JsonValue? {
  match obj {
    Obj(fields) => {
      let mut found : JsonValue? = None
      for f in fields {
        if f.0 == key {
          found = Some(f.1)
        }
      }
      found
    }
    _ => None
  }
}

///|
fn as_string(v : JsonValue?, key : String) -> Result[String, String] {
  match v {
    Some(Str(s)) => Ok(s)
    Some(_) => Err("字段 " + key + " 应为字符串")
    None => Err("缺少字段: " + key)
  }
}

///|
fn as_int(v : JsonValue?, key : String, default : Int) -> Result[Int, String] {
  match v {
    None => Ok(default)
    Some(Number(n)) => {
      // 只接受整数文本
      let chars = n.to_array()
      let mut i = 0
      let mut negative = false
      if i < chars.length() && chars[i] == '-' {
        negative = true
        i = i + 1
      }
      let mut value = 0
      let mut digits = 0
      let mut ok = true
      while i < chars.length() {
        if is_digit(chars[i]) {
          value = value * 10 + (chars[i].to_int() - '0'.to_int())
          digits = digits + 1
        } else {
          ok = false
        }
        i = i + 1
      }
      if ok && digits > 0 {
        Ok(if negative { -value } else { value })
      } else {
        Err("字段 " + key + " 应为整数: " + n)
      }
    }
    Some(_) => Err("字段 " + key + " 应为整数")
  }
}

///|
fn as_money(v : JsonValue?, key : String, default : Money) -> Result[Money, String] {
  match v {
    None => Ok(default)
    Some(Str(s)) => parse_money(s)
    Some(Number(n)) => parse_money(n)
    Some(_) => Err("字段 " + key + " 应为金额字符串或数字")
  }
}

///|
/// 数量字段：接受数字（最多两位小数）或字符串，转为 quantity_x100。
fn as_quantity_x100(v : JsonValue?, key : String) -> Result[Int, String] {
  match v {
    None => Err("缺少字段: " + key)
    Some(Number(n)) =>
      match parse_money(n) {
        Ok(m) => if m.cents > 2147483647 || m.cents < -2147483648 {
          Err("字段 " + key + " 数量超出范围")
        } else {
          Ok(m.cents.to_int())
        }
        Err(e) => Err("字段 " + key + " 数量非法: " + e)
      }
    Some(Str(s)) =>
      match parse_money(s) {
        Ok(m) => if m.cents > 2147483647 || m.cents < -2147483648 {
          Err("字段 " + key + " 数量超出范围")
        } else {
          Ok(m.cents.to_int())
        }
        Err(e) => Err("字段 " + key + " 数量非法: " + e)
      }
    Some(_) => Err("字段 " + key + " 应为数量数字")
  }
}

///|
/// 从 JSON 文本读入报价单。
/// 格式：{"title":"...","waste_bp":500,"discount_bp":9000,
///        "shipping":"50.00","installation":"200.00",
///        "items":[{"name":"瓷砖","unit":"㎡","unit_price":"89.90",
///                  "cost_price":"60.00","quantity":25.5}]}
/// waste_bp/discount_bp/shipping/installation/cost_price 可省略。
pub fn quote_from_json(text : String) -> Result[Quote, String] {
  match parse_json(text) {
    Err(e) => Err(e)
    Ok(root) => {
      let title = match as_string(field(root, "title"), "title") {
        Ok(t) => t
        Err(_) => "报价"
      }
      match as_int(field(root, "waste_bp"), "waste_bp", 0) {
        Err(e) => Err(e)
        Ok(waste_bp) =>
          match as_int(field(root, "discount_bp"), "discount_bp", 10000) {
            Err(e) => Err(e)
            Ok(discount_bp) =>
              match as_money(field(root, "shipping"), "shipping", { cents: 0 }) {
                Err(e) => Err(e)
                Ok(shipping) =>
                  match as_money(
                    field(root, "installation"),
                    "installation",
                    { cents: 0 },
                  ) {
                    Err(e) => Err(e)
                    Ok(installation) =>
                      match field(root, "items") {
                        Some(Arr(raw_items)) => {
                          let items : Array[Item] = []
                          let mut err : String? = None
                          for raw in raw_items {
                            if err is None {
                              match as_string(field(raw, "name"), "name") {
                                Err(e) => err = Some(e)
                                Ok(name) => {
                                  let unit = match as_string(
                                    field(raw, "unit"),
                                    "unit",
                                  ) {
                                    Ok(u) => u
                                    Err(_) => "件"
                                  }
                                  match as_money(
                                    field(raw, "unit_price"),
                                    "unit_price",
                                    { cents: -1 },
                                  ) {
                                    Err(e) => err = Some(e)
                                    Ok(unit_price) =>
                                      if unit_price.cents < 0 &&
                                        field(raw, "unit_price") is None {
                                        err = Some("缺少字段: unit_price")
                                      } else {
                                        match as_money(
                                          field(raw, "cost_price"),
                                          "cost_price",
                                          { cents: 0 },
                                        ) {
                                          Err(e) => err = Some(e)
                                          Ok(cost_price) =>
                                            match as_quantity_x100(
                                              field(raw, "quantity"),
                                              "quantity",
                                            ) {
                                              Err(e) => err = Some(e)
                                              Ok(quantity_x100) =>
                                                items.push({
                                                  name,
                                                  unit,
                                                  unit_price,
                                                  cost_price,
                                                  quantity_x100,
                                                })
                                            }
                                        }
                                      }
                                  }
                                }
                              }
                            }
                          }
                          match err {
                            Some(e) => Err(e)
                            None => {
                              let q : Quote = {
                                title,
                                items,
                                waste_bp,
                                discount_bp,
                                shipping,
                                installation,
                              }
                              match validate(q) {
                                Some(e) => Err(e)
                                None => Ok(q)
                              }
                            }
                          }
                        }
                        Some(_) => Err("字段 items 应为数组")
                        None => Err("缺少字段: items")
                      }
                  }
              }
          }
      }
    }
  }
}

///|
/// 把计算结果输出为 JSON 文本（金额均为分，另附格式化总计）。
pub fn result_to_json(r : QuoteResult) -> String {
  let item_objs : Array[JsonValue] = []
  for line in r.items {
    item_objs.push(
      Obj([
        ("name", Str(line.name)),
        ("unit", Str(line.unit)),
        ("quantity_x100", Number(line.quantity_x100.to_string())),
        (
          "quantity_with_waste_x100",
          Number(line.quantity_with_waste_x100.to_string()),
        ),
        ("subtotal_cents", Number(line.subtotal_cents.to_string())),
        ("cost_cents", Number(line.cost_cents.to_string())),
      ]),
    )
  }
  stringify_json(
    Obj([
      ("items", Arr(item_objs)),
      ("subtotal_cents", Number(r.subtotal_cents.to_string())),
      (
        "discounted_subtotal_cents",
        Number(r.discounted_subtotal_cents.to_string()),
      ),
      ("shipping_cents", Number(r.shipping_cents.to_string())),
      ("installation_cents", Number(r.installation_cents.to_string())),
      ("total_cents", Number(r.total_cents.to_string())),
      ("total", Str(format_money({ cents: r.total_cents }))),
      ("cost_total_cents", Number(r.cost_total_cents.to_string())),
      ("profit_cents", Number(r.profit_cents.to_string())),
      ("margin_bp", Number(r.margin_bp.to_string())),
    ]),
  )
}
