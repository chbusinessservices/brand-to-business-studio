# 03 — Inventory and Product Profitability Model

**Status:** Formula model prepared; actual costs and inventory counts not supplied. Previously recorded baseline: five visible haircare SKUs, indicative $14.99–$34.99 price range; reconfirm in Shopify.

## Required SKU inputs
SKU/variant; retail price (ex tax); approved discount; landed unit cost; packaging; pick/pack; shipping subsidy; payment fee; channel fee; actual returns/refunds; saleable inventory; committed/inbound stock; supplier lead time; proposed CH commission eligibility.

## Formulas
- Net selling price = retail price − approved discount.
- Collected net sales base = cash collected for product less separately stated tax, actual refunds/returns, accepted chargebacks and any freight exclusion agreed in writing.
- Gross profit = net selling price − landed unit cost.
- Gross margin % = gross profit ÷ net selling price.
- Variable selling costs = packaging + pick/pack + shipping subsidy + payment fee + channel fee + proposed CH commission.
- Contribution = collected net sales base − landed unit cost − variable selling costs.
- Contribution margin % = contribution ÷ collected net sales base.
- Break-even units = fixed cost ÷ contribution per unit (only if contribution is positive).
- Reorder point = average daily unit sales × supplier lead time + safety stock.

A refund reserve may be used for planning scenarios; commission statements must use actual collected cash and documented deductions, not a reserve.

## Synthetic example
The dashboard calculator can load an illustrative scenario ($24.99 selling price, $7.50 landed cost, $3.00 fulfillment, 2% refund reserve and 3% channel/payment fee). These values are synthetic and are not Organic Beauty Co. records.

## Controls
Separate saleable, reserved, damaged, returned and inbound units. Do not oversell available-to-promise stock. Set SKU reorder points and owner approval thresholds. Review aged inventory, stockout risk and contribution weekly. Do not launch bundles before stock and compatibility are confirmed. Keep marketplace stock buffers separate if synchronization is not reliable.

## Decision rules
Pause/reprice an offer if contribution is zero or negative. Rank products using contribution dollars, margin and repeat purchase—not revenue alone. Approve discount floors. Model wholesale separately with case packs, shipping, payment terms and CH commission.

**Missing:** exact product names/SKUs, prices, costs, stock, order volume, shipping, processor/channel fees, returns and lead times. No forecast until supplied.
