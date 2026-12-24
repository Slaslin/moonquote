///|
test "parse_money 合法输入" {
  assert_eq(parse_money("12"), Ok({ cents: 1200 }))
  assert_eq(parse_money("12.3"), Ok({ cents: 1230 }))
  assert_eq(parse_money("12.34"), Ok({ cents: 1234 }))
  assert_eq(parse_money("¥1,234.50"), Ok({ cents: 123450 }))
  assert_eq(parse_money("-5.00"), Ok({ cents: -500 }))
  assert_eq(parse_money(" 0.01 "), Ok({ cents: 1 }))
}

///|
test "parse_money 拒绝非法输入" {
  assert_true(parse_money("12.345") is Err(_))
  assert_true(parse_money("") is Err(_))
  assert_true(parse_money("abc") is Err(_))
  assert_true(parse_money("12.") is Err(_))
  assert_true(parse_money(".5") is Err(_))
}

///|
test "format_money 千分位与负数" {
  assert_eq(format_money({ cents: 123450 }), "¥1,234.50")
  assert_eq(format_money({ cents: 100 }), "¥1.00")
  assert_eq(format_money({ cents: 5 }), "¥0.05")
  assert_eq(format_money({ cents: -500 }), "-¥5.00")
  assert_eq(format_money({ cents: 123456789 }), "¥1,234,567.89")
}

///|
test "round_div 四舍五入" {
  assert_eq(round_div(150, 100), 2)
  assert_eq(round_div(149, 100), 1)
  assert_eq(round_div(-150, 100), -2)
  assert_eq(round_div(0, 100), 0)
}

///|
fn sample_quote() -> Quote {
  {
    title: "整装报价",
    items: [
      {
        name: "瓷砖",
        unit: "㎡",
        unit_price: { cents: 8990 },
        cost_price: { cents: 6000 },
        quantity_x100: 2550,
      },
      {
        name: "板材",
        unit: "张",
        unit_price: { cents: 18000 },
        cost_price: { cents: 12000 },
        quantity_x100: 1000,
      },
    ],
    waste_bp: 500,
    discount_bp: 9000,
    shipping: { cents: 5000 },
    installation: { cents: 20000 },
  }
}

///|
test "calc_quote 分步计算" {
  // 瓷砖含损耗数量 25.5*1.05=26.775 -> 26.78㎡，小计 26.78*89.90=2407.522 -> 240752分
  // 板材含损耗数量 10*1.05=10.5张，小计 10.5*180=189000分
  // 小计 429752，九折 386777（429752*0.9=386776.8 四舍五入）
  // 总计 386777+5000+20000=411777
  match calc_quote(sample_quote()) {
    Ok(r) => {
      assert_eq(r.items[0].quantity_with_waste_x100, 2678)
      assert_eq(r.items[0].subtotal_cents, 240752)
      assert_eq(r.items[1].subtotal_cents, 189000)
      assert_eq(r.subtotal_cents, 429752)
      assert_eq(r.discounted_subtotal_cents, 386777)
      assert_eq(r.total_cents, 411777)
      // 成本: 26.78*60=160680, 10.5*120=126000, 合计286680; 毛利100097
      assert_eq(r.cost_total_cents, 286680)
      assert_eq(r.profit_cents, 100097)
      assert_true(r.margin_bp > 2500 && r.margin_bp < 2700)
    }
    Err(e) => fail(e)
  }
}

///|
test "calc_quote 校验拦截" {
  let bad = { ..sample_quote(), waste_bp: 20000 }
  assert_true(calc_quote(bad) is Err(_))
  let empty = { ..sample_quote(), items: [] }
  assert_true(calc_quote(empty) is Err(_))
}

///|
test "min_price_for_margin 反推售价" {
  // 成本60元，目标毛利率40% -> 售价100元
  assert_eq(min_price_for_margin(6000, 4000), Ok(10000))
  assert_eq(min_price_for_margin(6000, 0), Ok(6000))
  assert_true(min_price_for_margin(6000, 10000) is Err(_))
}

///|
test "render_quote 客户版隐藏成本、内部版含毛利" {
  let q = sample_quote()
  match calc_quote(q) {
    Ok(r) => {
      let customer = render_quote(q, r, false)
      let internal = render_quote(q, r, true)
      assert_true(customer.contains("总计: ¥4,117.77"))
      assert_false(customer.contains("毛利"))
      assert_true(internal.contains("毛利"))
      assert_true(internal.contains("成本合计"))
    }
    Err(e) => fail(e)
  }
}

///|
test "JSON 输入输出往返" {
  let text =
    "{\"title\":\"瓷砖报价\",\"waste_bp\":500,\"discount_bp\":9000,\"shipping\":\"50.00\",\"installation\":200,\"items\":[{\"name\":\"瓷砖\",\"unit\":\"㎡\",\"unit_price\":\"89.90\",\"cost_price\":\"60.00\",\"quantity\":25.5}]}"
  match quote_from_json(text) {
    Ok(q) => {
      assert_eq(q.items.length(), 1)
      assert_eq(q.items[0].quantity_x100, 2550)
      assert_eq(q.shipping.cents, 5000)
      assert_eq(q.installation.cents, 20000)
      match calc_quote(q) {
        Ok(r) => {
          let out = result_to_json(r)
          assert_true(out.contains("\"total_cents\":"))
          match parse_json(out) {
            Ok(_) => ()
            Err(e) => fail(e)
          }
        }
        Err(e) => fail(e)
      }
    }
    Err(e) => fail(e)
  }
}

///|
test "JSON 校验错误有明确报错" {
  assert_true(quote_from_json("{}") is Err(_))
  assert_true(quote_from_json("{\"items\":[{\"name\":\"x\",\"quantity\":1}]}") is Err(_))
  assert_true(
    quote_from_json(
      "{\"waste_bp\":99999,\"items\":[{\"name\":\"x\",\"unit_price\":\"1.00\",\"quantity\":1}]}",
    ) is Err(_),
  )
  assert_true(parse_json("{bad json") is Err(_))
}

///|
test "回归：大额小计不溢出（300件×8万元五折）" {
  // 初审驳回案例：小计 24 亿分超出 Int32，折扣前不得转回 32 位
  let q : Quote = {
    title: "大额",
    items: [{
      name: "设备",
      unit: "件",
      unit_price: { cents: 8000000 },
      cost_price: { cents: 0 },
      quantity_x100: 30000,
    }],
    waste_bp: 0,
    discount_bp: 5000,
    shipping: { cents: 0 },
    installation: { cents: 0 },
  }
  match calc_quote(q) {
    Ok(r) => {
      assert_eq(r.items[0].subtotal_cents, 2400000000)
      assert_eq(r.subtotal_cents, 2400000000)
      assert_eq(r.discounted_subtotal_cents, 1200000000)
      assert_eq(r.total_cents, 1200000000)
    }
    Err(e) => fail(e)
  }
  assert_eq(parse_money("80000.00"), Ok({ cents: 8000000 }))
  assert_eq(format_money({ cents: 2400000000 }), "¥24,000,000.00")
}

///|
test "超大金额边界与溢出检查" {
  // 上限内可解析，超上限明确报错而非溢出回绕
  assert_true(parse_money("9000000000000.00") is Ok(_))
  assert_true(parse_money("9000000000000.01") is Err(_))
  assert_true(parse_money("99999999999999999999") is Err(_))
  assert_true(parse_money("-99999999999999999999") is Err(_))
  // 数量×单价乘法溢出被拦截
  let q : Quote = {
    title: "溢出",
    items: [{
      name: "x",
      unit: "件",
      unit_price: { cents: 900000000000000 },
      cost_price: { cents: 0 },
      quantity_x100: 2000000000,
    }],
    waste_bp: 0,
    discount_bp: 10000,
    shipping: { cents: 0 },
    installation: { cents: 0 },
  }
  assert_true(calc_quote(q) is Err(_))
}
