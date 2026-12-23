///|
/// CLI 示例：
///   moon run cmd/main                # 内置示例报价（客户版+内部版+JSON）
///   moon run cmd/main -- '<json>'    # 用 JSON 字符串报价，输出客户版文本
///   moon run cmd/main -- --json '<json>'  # 输出 JSON 结果
fn demo_json() -> String {
  "{\"title\":\"整装报价示例\",\"waste_bp\":500,\"discount_bp\":9000,\"shipping\":\"50.00\",\"installation\":\"200.00\",\"items\":[{\"name\":\"瓷砖\",\"unit\":\"㎡\",\"unit_price\":\"89.90\",\"cost_price\":\"60.00\",\"quantity\":25.5},{\"name\":\"板材\",\"unit\":\"张\",\"unit_price\":\"180.00\",\"cost_price\":\"120.00\",\"quantity\":10}]}"
}

///|
fn run(text : String, json_out : Bool) -> Unit {
  match @lib.quote_from_json(text) {
    Err(e) => println("输入错误: " + e)
    Ok(q) =>
      match @lib.calc_quote(q) {
        Err(e) => println("计算错误: " + e)
        Ok(r) =>
          if json_out {
            println(@lib.result_to_json(r))
          } else {
            println(@lib.render_quote(q, r, false))
            println("--- 内部版 ---")
            println(@lib.render_quote(q, r, true))
          }
      }
  }
}

///|
fn main {
  let args = @env.args()
  let mut json_out = false
  let mut input : String? = None
  for i = 1; i < args.length(); i = i + 1 {
    if args[i] == "--json" {
      json_out = true
    } else if args[i] != "--" {
      input = Some(args[i])
    }
  }
  match input {
    Some(text) => run(text, json_out)
    None => run(demo_json(), json_out)
  }
}
