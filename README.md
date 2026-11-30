# DE_homework — StyleHub dbt

Bài tập về nhà môn Data Engineering. Project dbt (BigQuery) nằm trong thư mục [`stylehub_dbt/`](stylehub_dbt).

| Buổi | Nội dung | Chi tiết |
|---|---|---|
| Buổi 7 | `daily_revenue`, `check_amount`, sửa join fan-out ở `fact_order_items`, lineage | [BUOI_7.md](BUOI_7.md) |
| Buổi 8 | `gold_revenue_by_month_category`, generic test trong `_gold.yml`, singular test so Gold với Silver | [BUOI_8.md](BUOI_8.md) |
| Buổi 9 | `fact_order_items` incremental merge (`order_item_key`), `users_snapshot` + `dim_users_type2`, so MB full-refresh vs incremental | [BTVN_B9.md](BTVN_B9.md) |

## Chạy project

`profiles.yml` và file key service account **không** nằm trong repo. Trước khi chạy, cần set các biến môi trường:

```powershell
$env:DBT_GCP_PROJECT = "<gcp-project-id>"
$env:DBT_DATASET     = "stylehub_dbt"
$env:DBT_LOCATION    = "asia-southeast1"
$env:DBT_KEYFILE     = "<đường dẫn tới file key .json>"
```

```bash
cd stylehub_dbt
dbt deps
dbt build
```
