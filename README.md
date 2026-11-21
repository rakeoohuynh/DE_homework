# stylehub_dbt — Bài tập Buổi 8

Project dbt (BigQuery) xây dựng các lớp Silver và Gold cho dữ liệu StyleHub. Buổi 8 thêm bảng Gold doanh thu theo tháng và category, kèm test.

## File của Buổi 8

```
stylehub_dbt/
├── models/gold/gold_revenue_by_month_category.sql   # Phần 1: bảng Gold
├── models/gold/_gold.yml                            # Phần 2: 4 generic test
└── tests/assert_gold_revenue_matches_silver.sql     # Phần 2: singular test so Gold với Silver
```

## Phần 1 — `gold_revenue_by_month_category`

Mỗi dòng là một cặp (tháng đặt đơn, category):

| Cột | Ý nghĩa |
|---|---|
| `order_month` | Ngày đầu tháng đặt đơn (`DATE_TRUNC(order_date, MONTH)`) |
| `category` | Category của sản phẩm |
| `total_orders` | Số đơn khác nhau (`COUNT(DISTINCT order_id)`) |
| `revenue` | Tổng `amount` |
| `profit` | Tổng `amount - total_cost` |

- Nguồn: `fact_order_items` JOIN `fact_orders` (theo `order_id`), LEFT JOIN `dim_products` (theo `product_id`).
- Bỏ các đơn có trạng thái `Cancelled` và `Returned`.
- Dùng LEFT JOIN với `dim_products` để không mất doanh thu. Nếu sản phẩm không khớp thì `category` sẽ là NULL và bị test bắt.

## Phần 2 — Test

**Trong `_gold.yml`:**

| Test | Kiểm tra |
|---|---|
| `dbt_utils.unique_combination_of_columns` | Mỗi cặp (`order_month`, `category`) chỉ có một dòng |
| `dbt_utils.accepted_range` (min 0) | `revenue` không âm |
| `not_null` | `order_month` không null |
| `not_null`, **severity: warn** | `category` không null |

Test `category` để mức `warn` vì category NULL chỉ xảy ra khi món hàng không khớp `dim_products`. Lúc đó doanh thu vẫn đúng, nên chỉ cần cảnh báo để điều tra, không chặn cả pipeline.

**Singular test `assert_gold_revenue_matches_silver.sql`:** so tổng `revenue` của Gold với tổng `amount` tính lại từ `fact_order_items` + `fact_orders`, cùng rule bỏ Cancelled/Returned. Nếu lệch quá 0.01 thì test trả về 1 dòng gồm `gold_revenue`, `silver_revenue` và `diff`.

## Phần 3 — Kết quả chạy

```bash
dbt build --select gold_revenue_by_month_category
```

- **Lần 1:** 7/7 thành công (1 model + 5 test + 1 hook).
- **Thử làm lỗi:** đổi filter thành `not in ('Cancelled')` (quên bỏ `Returned`) → `assert_gold_revenue_matches_silver` **fail** (1 dòng, Gold lớn hơn Silver vì cộng thêm doanh thu đơn Returned). 4 test còn lại vẫn pass. Nguyên nhân đã ghi trong comment ở đầu file test.
- **Sau khi sửa lại filter:** test pass.

## Chạy project

`profiles.yml` và file key service account **không** nằm trong repo. Trước khi chạy, cần set các biến môi trường:

```powershell
$env:DBT_GCP_PROJECT = "<gcp-project-id>"
$env:DBT_DATASET     = "stylehub_dbt"
$env:DBT_LOCATION    = "asia-southeast1"
$env:DBT_KEYFILE     = "<đường dẫn tới file key .json>"
```

```bash
dbt deps
dbt build --select gold_revenue_by_month_category
```

---

## Buổi 7 (bài trước)

- `models/gold/daily_revenue.sql`: doanh thu theo ngày. Đồng thời sửa lỗi join fan-out ở `fact_order_items` (chỉ giữ phiên bản mới nhất của mỗi đơn trước khi JOIN).
- `analyses/check_amount.sql`: kiểm tra `amount = sale_price * quantity`, kết quả 0 dòng lệch.
- Lineage của `daily_revenue`:

![Lineage daily_revenue](stylehub_dbt/images/lineage.png)
