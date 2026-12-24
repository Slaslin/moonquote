# moonquote —— 通用报价计算库（MoonBit）

把日常报价的计算规则做成一个金额精确到分、可测试、可复用的 MoonBit 库 + 命令行示例，
输出可直接发给客户的报价文本。适用于装修、批发、零售、服务等需要「多品项 + 损耗 +
折扣 + 运费/安装费 + 毛利」报价的场景，不绑定具体行业。

## 设计取舍

- **金额整数分**：所有金额以「分」为单位的整数存储；解析拒绝超过两位小数，
  不做静默四舍五入。
- **舍入点明确**：四舍五入到分只发生在乘法环节（数量×单价、损耗、折扣），
  金额全程用 Int64 宽整数结算（`Money.cents` 及所有 `*_cents` 均为 Int64），小计等中间金额不转回 32 位；上限 `MAX_CENTS` = 9e14 分（¥9,000,000,000,000.00），`parse_money`/`calc_quote` 对超限与乘法溢出明确报错。回归测试覆盖 300 件 × ¥80,000 五折（小计 2,400,000,000 分）等大额场景。
- **数量/比率整数化**：数量用「百分之一单位」（2.5 → 250），损耗率/折扣/毛利率
  用基点（5% → 500，九折 → 9000），全程整数运算，结果可复现、可审计。
- **零第三方依赖**：只用 MoonBit 标准库；JSON 解析为自研最小实现，数字保留原始文本
  避免浮点误差。明确不做 GUI、库存/订单管理、多币种、税率发票、不联网。

## 功能

1. 金额解析/格式化：`parse_money("¥1,234.50")`、`format_money`（千分位、两位小数）。
2. 报价模型：品项（名称/单位/单价/成本价/数量）、损耗率、整单折扣、运费、安装费，
   逐项小计、含损耗数量、折后小计、总价分步可查（`calc_quote`）。
3. 毛利测算：单项与整单成本、毛利额、毛利率；`min_price_for_margin` 按目标毛利率
   反推最低售价。运费/安装费按代收代付不计入毛利。
4. 报价文本：客户版（隐藏成本）与内部版（含成本/毛利）两种纯文本输出（`render_quote`）。
5. JSON 输入输出：`quote_from_json` 读入报价单（字段校验、明确报错），
   `result_to_json` 输出结果 JSON。
6. 命令行示例：见下。

## 运行

需要 MoonBit 工具链（`moon` 命令）：

```bash
moon test                 # 运行全部单元测试
moon run cmd/main         # 内置示例：客户版 + 内部版报价文本
moon run cmd/main -- --json '<报价JSON>'   # 输出 JSON 结果
```

报价 JSON 格式（`waste_bp`/`discount_bp`/`shipping`/`installation`/`cost_price` 可省略）：

```json
{
  "title": "整装报价示例",
  "waste_bp": 500,
  "discount_bp": 9000,
  "shipping": "50.00",
  "installation": "200.00",
  "items": [
    {"name": "瓷砖", "unit": "㎡", "unit_price": "89.90", "cost_price": "60.00", "quantity": 25.5},
    {"name": "板材", "unit": "张", "unit_price": "180.00", "cost_price": "120.00", "quantity": 10}
  ]
}
```

示例输出（客户版）：

```text
【报价单】整装报价示例
--------------------------------
1. 瓷砖  26.78㎡ × ¥89.90 = ¥2,407.52
2. 板材  10.5张 × ¥180.00 = ¥1,890.00
--------------------------------
损耗率: 5%（数量已含损耗）
货款小计: ¥4,297.52
整单折扣: 90%，折后 ¥3,867.77
运费: ¥50.00
安装费: ¥200.00
总计: ¥4,117.77
```

`examples/` 下有三个场景示例 JSON（损耗、安装费、折扣+运费），可直接作为
`moon run cmd/main -- '<json>'` 的输入参考。

## API 速览

| 函数 | 说明 |
|---|---|
| `parse_money(String) -> Result[Money, String]` | 解析金额为分，拒绝超过两位小数 |
| `format_money(Money) -> String` | 千分位格式化，如 `¥1,234.50` |
| `calc_quote(Quote) -> Result[QuoteResult, String]` | 分步计算小计/折扣/总价/毛利 |
| `render_quote(Quote, QuoteResult, Bool) -> String` | 客户版/内部版报价文本 |
| `quote_from_json(String) -> Result[Quote, String]` | JSON 读入报价单 |
| `result_to_json(QuoteResult) -> String` | 结果输出 JSON |
| `min_price_for_margin(Int64, Int) -> Result[Int64, String]` | 目标毛利率反推最低售价 |

## 许可证

MIT，见 [LICENSE](LICENSE)。
