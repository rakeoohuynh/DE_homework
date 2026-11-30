# BTVN Buổi 9 — Incremental `fact_order_items` và snapshot `users`

## Phần 1 — `fact_order_items` chỉ thêm

File: [`stylehub_dbt/models/silver/fact_order_items.sql`](stylehub_dbt/models/silver/fact_order_items.sql)

- `materialized='incremental'`, `incremental_strategy='merge'`, `unique_key='order_item_key'`.
- `order_item_key = generate_surrogate_key(['id', 'created_at', 'updated_at'])`: một phiên bản của món hàng được nhận diện bằng id và thời điểm tạo/sửa ở nguồn. Sửa `sale_price` / `quantity` ở nguồn thì `updated_at` đổi, nên sinh khóa mới và thêm dòng mới, không ghi đè.
- Dedup trong lô: `latest_rank('order_item_key')`.
- Thêm `created_at`, `updated_at`, `ingested_at` (từ `_airbyte_extracted_at`).
- Bộ lọc incremental: `_airbyte_extracted_at >= (select max(ingested_at) from {{ this }})`.
- `_silver.yml`: bỏ `unique_combination_of_columns(order_id, product_id)`, thêm `unique` + `not_null` cho `order_item_key`. Bỏ luôn `unique` trên `order_item_id` vì một món hàng giờ có nhiều phiên bản. Giữ `expression_is_true` và `relationships`.

## Phần 2 — Snapshot `users` và `dim_users_type2`

- [`models/silver/users_latest.sql`](stylehub_dbt/models/silver/users_latest.sql) (ephemeral): bản mới nhất của mỗi `id` từ Bronze `users`.
- [`snapshots/users_snapshot.yml`](stylehub_dbt/snapshots/users_snapshot.yml): strategy `check`, `unique_key: id`, tên cột meta giống `products_snapshot`. `check_cols` gồm tên, email, giới tính, địa chỉ. Bỏ `age`, `latitude`/`longitude`, `traffic_source` (lý do ghi trong comment trên `check_cols`).
- [`models/silver/dim_users_type2.sql`](stylehub_dbt/models/silver/dim_users_type2.sql): `user_key`, `user_id`, các thuộc tính, `valid_from`, `valid_to`, `is_current`. Test `unique` + `not_null` cho `user_key`.

## Phần 3 — Số dòng

**`fact_order_items`** (không đổi gì ở nguồn giữa các lần):

| Lần chạy | Lệnh | Số dòng |
|---|---|---|
| 1 | `dbt run --select fact_order_items --full-refresh` | 897,838 |
| 2 | `dbt run --select fact_order_items` | 897,838 |
| 3 | `dbt run --select fact_order_items` | 897,838 |

Số dòng không đổi: các dòng đọc lại (do bộ lọc `>=`) được `merge` theo `order_item_key` nên không bị nhân đôi.

**`users_snapshot`**:

| Lần chạy | Lệnh | MB | Số dòng |
|---|---|---|---|
| 1 | `dbt snapshot --select users_snapshot` | 28.41 | 151,341 |
| 2 | `dbt snapshot --select users_snapshot` | 32.23 | 151,341 |

Số dòng không đổi: lần 2 không có user nào đổi giá trị ở các cột `check_cols`, nên snapshot không đóng phiên bản cũ hay thêm phiên bản mới. Lần 2 đọc nhiều MB hơn vì snapshot phải so bảng nguồn với bảng snapshot đã có.

`dbt run --select dim_users_type2`: thành công (29.92 MB).

`dbt test --select fact_order_items dim_users_type2`: **12/12 test pass**, gồm `unique` + `not_null` cho `order_item_key` và `user_key`, `expression_is_true` (amount = sale_price * quantity), hai test `relationships`, cùng các singular test liên quan.

## Phần 4 — MB của `fact_order_items`

| Lần chạy | MB (theo `log_bytes_processed`) |
|---|---|
| Full-refresh | 95.31 |
| Incremental lần 1 | 159.30 |
| Incremental lần 2 | 159.30 |

**Nhận xét:**

1. Bản incremental **không** đọc ít hơn mà còn đọc **nhiều hơn** full-refresh khoảng 64 MB (159.30 so với 95.31, tăng ~67%).
2. Bảng Bronze `order_items` không partition theo `_airbyte_extracted_at`, nên điều kiện `WHERE` trên cột này chỉ lọc dòng chứ không giảm byte quét. BigQuery vẫn đọc toàn bộ các cột cần dùng, nên phần đọc nguồn vẫn ~95 MB như full-refresh.
3. `fact_orders` cũng bị quét toàn bộ mỗi lần để lấy phiên bản mới nhất của đơn trước khi JOIN.
4. `merge` phải quét bảng đích `fact_order_items` (~900 nghìn dòng) để so `order_item_key` với lô mới. Đây là phần đội thêm ~64 MB. Câu `select max(ingested_at) from {{ this }}` cũng đọc thêm một cột của bảng đích.
5. Hai lần incremental bằng nhau (159.30 MB) dù không có dòng mới, vì chi phí phụ thuộc vào kích thước bảng được quét chứ không phụ thuộc số dòng thực sự thay đổi.
6. Với bảng nhỏ như StyleHub, incremental chưa có lợi về byte. Nó chỉ có lợi khi bảng nguồn partition theo cột lọc (ví dụ partition theo ngày `_airbyte_extracted_at`) và bảng đích được partition/cluster theo khóa merge, hoặc dùng `incremental_predicates` để giới hạn phần bảng đích phải quét.
