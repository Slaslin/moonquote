///|
/// moonquote —— 通用报价计算库
///
/// 设计取舍：
/// - 金额一律以「分」为单位的整数存储，解析拒绝超过两位小数，不做静默四舍五入；
/// - 舍入（四舍五入到分）只发生在乘法环节：数量×单价、损耗、折扣；
/// - 数量用「百分之一单位」整数表示（2.5 -> 250），损耗率/折扣用基点
///   （5% -> 500，九折 -> 9000），全程整数运算，结果可复现、可审计；
/// - 零第三方依赖，只用 MoonBit 标准库；不联网、不做 GUI/库存/多币种。

///|
/// 金额，单位：分。负数表示退款/冲抵。
#derive(Debug, Eq)
pub(all) struct Money {
  cents : Int
}

///|
/// 报价品项。quantity_x100 为数量×100（支持两位小数数量），
/// unit_price / cost_price 为每单位售价/成本价（分）。
#derive(Debug, Eq)
pub(all) struct Item {
  name : String
  unit : String
  unit_price : Money
  cost_price : Money
  quantity_x100 : Int
}

///|
/// 报价单。waste_bp 损耗率基点（0..10000），discount_bp 折扣基点
/// （10000 = 不打折，9000 = 九折），shipping / installation 为运费/安装费。
#derive(Debug, Eq)
pub(all) struct Quote {
  title : String
  items : Array[Item]
  waste_bp : Int
  discount_bp : Int
  shipping : Money
  installation : Money
}

///|
/// 单项计算结果，金额单位均为分。
#derive(Debug, Eq)
pub(all) struct ItemResult {
  name : String
  unit : String
  quantity_x100 : Int
  quantity_with_waste_x100 : Int
  subtotal_cents : Int
  cost_cents : Int
}

///|
/// 整单计算结果，分步可查，金额单位均为分。
/// total = discounted_subtotal + shipping + installation
/// profit = total - cost_total - shipping - installation（运费/安装费按代收代付不计毛利）
#derive(Debug, Eq)
pub(all) struct QuoteResult {
  items : Array[ItemResult]
  subtotal_cents : Int
  discounted_subtotal_cents : Int
  shipping_cents : Int
  installation_cents : Int
  total_cents : Int
  cost_total_cents : Int
  profit_cents : Int
  /// 毛利率基点 = profit / discounted_subtotal；分母为 0 时为 0。
  margin_bp : Int
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// 四舍五入除法：round_div(n, d) = round(n / d)，d > 0，负数对称处理。
pub fn round_div(n : Int, d : Int) -> Int {
  mul_div(n, 1, d)
}

///|
/// 四舍五入乘除：round(a * b / d)，中间结果用 Int64 避免 32 位溢出。
pub fn mul_div(a : Int, b : Int, d : Int) -> Int {
  let n = a.to_int64() * b.to_int64()
  let dd = d.to_int64()
  let half = dd / 2
  if n >= 0 {
    ((n + half) / dd).to_int()
  } else {
    (-((-n + half) / dd)).to_int()
  }
}

///|
/// 解析金额字符串为分。接受 "12"、"12.3"、"12.34"、"¥1,234.50"、"-5.00"。
/// 拒绝：空串、超过两位小数、非数字字符、千分位位置错误之外的杂质。
pub fn parse_money(s : String) -> Result[Money, String] {
  let chars = s.to_array()
  let mut i = 0
  let mut negative = false
  // 跳过首尾空白
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i = i + 1
  }
  if i < chars.length() && chars[i] == '-' {
    negative = true
    i = i + 1
  }
  if i < chars.length() && (chars[i] == '¥' || chars[i] == '￥') {
    i = i + 1
  }
  let mut yuan = 0
  let mut int_digits = 0
  while i < chars.length() && (is_digit(chars[i]) || chars[i] == ',') {
    if chars[i] != ',' {
      yuan = yuan * 10 + (chars[i].to_int() - '0'.to_int())
      int_digits = int_digits + 1
    }
    i = i + 1
  }
  if int_digits == 0 {
    return Err("金额缺少整数部分: " + s)
  }
  let mut frac_cents = 0
  if i < chars.length() && chars[i] == '.' {
    i = i + 1
    let mut frac_digits = 0
    let mut frac = 0
    while i < chars.length() && is_digit(chars[i]) {
      frac = frac * 10 + (chars[i].to_int() - '0'.to_int())
      frac_digits = frac_digits + 1
      i = i + 1
    }
    if frac_digits == 0 {
      return Err("金额小数点后缺少数字: " + s)
    }
    if frac_digits > 2 {
      return Err("金额超过两位小数，拒绝静默四舍五入: " + s)
    }
    frac_cents = if frac_digits == 1 { frac * 10 } else { frac }
  }
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i = i + 1
  }
  if i != chars.length() {
    return Err("金额包含非法字符: " + s)
  }
  let cents = yuan * 100 + frac_cents
  Ok({ cents: if negative { -cents } else { cents } })
}

///|
/// 格式化金额：千分位 + 两位小数，如 ¥1,234.50；负数 -¥5.00。
pub fn format_money(m : Money) -> String {
  let negative = m.cents < 0
  let abs_cents = if negative { -m.cents } else { m.cents }
  let yuan = abs_cents / 100
  let frac = abs_cents % 100
  let digits = yuan.to_string().to_array()
  let mut grouped = ""
  for idx = 0; idx < digits.length(); idx = idx + 1 {
    if idx > 0 && (digits.length() - idx) % 3 == 0 {
      grouped = grouped + ","
    }
    grouped = grouped + digits[idx].to_string()
  }
  let frac_str = if frac < 10 { "0" + frac.to_string() } else { frac.to_string() }
  (if negative { "-" } else { "" }) + "¥" + grouped + "." + frac_str
}

///|
/// 数量×100 的显示：250 -> "2.50"，300 -> "3"。
pub fn format_quantity(quantity_x100 : Int) -> String {
  let whole = quantity_x100 / 100
  let frac = quantity_x100 % 100
  if frac == 0 {
    whole.to_string()
  } else if frac % 10 == 0 {
    whole.to_string() + "." + (frac / 10).to_string()
  } else {
    whole.to_string() +
    "." +
    (if frac < 10 { "0" + frac.to_string() } else { frac.to_string() })
  }
}

///|
/// 校验报价单，返回错误说明；合法返回 None。
pub fn validate(q : Quote) -> String? {
  if q.items.length() == 0 {
    return Some("报价单至少需要一个品项")
  }
  if q.waste_bp < 0 || q.waste_bp > 10000 {
    return Some("损耗率基点越界（0..10000）: " + q.waste_bp.to_string())
  }
  if q.discount_bp < 0 || q.discount_bp > 10000 {
    return Some("折扣基点越界（0..10000）: " + q.discount_bp.to_string())
  }
  if q.shipping.cents < 0 || q.installation.cents < 0 {
    return Some("运费/安装费不能为负数")
  }
  for item in q.items {
    if item.name == "" {
      return Some("品项名称不能为空")
    }
    if item.quantity_x100 <= 0 {
      return Some("品项数量必须为正数: " + item.name)
    }
    if item.unit_price.cents < 0 || item.cost_price.cents < 0 {
      return Some("品项单价/成本价不能为负数: " + item.name)
    }
  }
  None
}

///|
/// 计算报价单。分步：逐项（含损耗数量）小计 -> 整单折扣 -> 加运费/安装费；
/// 毛利按折后货款减成本计，运费/安装费代收代付不计入毛利。
pub fn calc_quote(q : Quote) -> Result[QuoteResult, String] {
  match validate(q) {
    Some(err) => Err(err)
    None => {
      let results : Array[ItemResult] = []
      let mut subtotal = 0
      let mut cost_total = 0
      for item in q.items {
        let qty_waste = mul_div(item.quantity_x100, 10000 + q.waste_bp, 10000)
        let line = mul_div(qty_waste, item.unit_price.cents, 100)
        let cost = mul_div(qty_waste, item.cost_price.cents, 100)
        subtotal = subtotal + line
        cost_total = cost_total + cost
        results.push({
          name: item.name,
          unit: item.unit,
          quantity_x100: item.quantity_x100,
          quantity_with_waste_x100: qty_waste,
          subtotal_cents: line,
          cost_cents: cost,
        })
      }
      let discounted = mul_div(subtotal, q.discount_bp, 10000)
      let total = discounted + q.shipping.cents + q.installation.cents
      let profit = discounted - cost_total
      let margin = if discounted == 0 {
        0
      } else {
        mul_div(profit, 10000, discounted)
      }
      Ok({
        items: results,
        subtotal_cents: subtotal,
        discounted_subtotal_cents: discounted,
        shipping_cents: q.shipping.cents,
        installation_cents: q.installation.cents,
        total_cents: total,
        cost_total_cents: cost_total,
        profit_cents: profit,
        margin_bp: margin,
      })
    }
  }
}

///|
/// 目标毛利率反推最低售价：给定成本（分）与目标毛利率基点，
/// 返回满足 margin >= target 的最小售价（分）。target 须在 0..9999。
pub fn min_price_for_margin(
  cost_cents : Int,
  target_margin_bp : Int,
) -> Result[Int, String] {
  if cost_cents < 0 {
    return Err("成本不能为负数")
  }
  if target_margin_bp < 0 || target_margin_bp >= 10000 {
    return Err("目标毛利率基点须在 0..9999")
  }
  // price * (10000 - target) >= cost * 10000，向上取整
  let denom = 10000 - target_margin_bp
  Ok(((cost_cents.to_int64() * 10000 + denom.to_int64() - 1) / denom.to_int64()).to_int())
}

///|
fn percent_str(bp : Int) -> String {
  let whole = bp / 100
  let frac = bp % 100
  if frac == 0 {
    whole.to_string() + "%"
  } else {
    whole.to_string() +
    "." +
    (if frac < 10 { "0" + frac.to_string() } else { frac.to_string() }) +
    "%"
  }
}

///|
/// 渲染报价文本。internal=true 为内部版（含成本/毛利），false 为客户版（隐藏成本）。
pub fn render_quote(q : Quote, r : QuoteResult, internal : Bool) -> String {
  let mut out = "【报价单】" + q.title + "\n"
  out = out + "--------------------------------\n"
  for idx = 0; idx < q.items.length(); idx = idx + 1 {
    let item = q.items[idx]
    let line = r.items[idx]
    out = out +
      (idx + 1).to_string() +
      ". " +
      item.name +
      "  " +
      format_quantity(line.quantity_with_waste_x100) +
      item.unit +
      " × " +
      format_money(item.unit_price) +
      " = " +
      format_money({ cents: line.subtotal_cents }) +
      "\n"
    if internal {
      out = out +
        "   成本 " +
        format_money(item.cost_price) +
        "/" +
        item.unit +
        "，成本小计 " +
        format_money({ cents: line.cost_cents }) +
        "\n"
    }
  }
  out = out + "--------------------------------\n"
  if q.waste_bp > 0 {
    out = out + "损耗率: " + percent_str(q.waste_bp) + "（数量已含损耗）\n"
  }
  out = out + "货款小计: " + format_money({ cents: r.subtotal_cents }) + "\n"
  if q.discount_bp < 10000 {
    out = out +
      "整单折扣: " +
      percent_str(q.discount_bp) +
      "，折后 " +
      format_money({ cents: r.discounted_subtotal_cents }) +
      "\n"
  }
  if r.shipping_cents > 0 {
    out = out + "运费: " + format_money({ cents: r.shipping_cents }) + "\n"
  }
  if r.installation_cents > 0 {
    out = out +
      "安装费: " +
      format_money({ cents: r.installation_cents }) +
      "\n"
  }
  out = out + "总计: " + format_money({ cents: r.total_cents }) + "\n"
  if internal {
    out = out +
      "成本合计: " +
      format_money({ cents: r.cost_total_cents }) +
      "\n毛利: " +
      format_money({ cents: r.profit_cents }) +
      "（毛利率 " +
      percent_str(r.margin_bp) +
      "）\n"
  }
  out
}
