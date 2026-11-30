-- Bài tập về nhà: đối soát sản phẩm đã bị xóa ở nguồn
--
-- Mục tiêu: tìm sản phẩm còn trong dimension nhưng đã bị xóa ở nguồn, đánh dấu xóa mềm, và kiểm tra đơn cũ vẫn nối được.
--
-- Đầu vào có sẵn:
-- - `dim_products_t1` (Bài tập 1).
-- - Bronze `products` (`stylehub_ab_bronze.products`), stream Full refresh | Append: mỗi lần sync ghi lại cả bảng nguồn. Id đã bị xóa ở nguồn thì không còn xuất hiện ở lần sync cuối.
-- - `fact_order_items` (Buổi 5).
--
-- Cách nhận ra id đã bị xóa: lấy lần xuất hiện cuối của mỗi id (`MAX(_airbyte_extracted_at)`). Id nào có lần cuối cũ hơn lần sync mới nhất hơn 10 phút thì không còn ở nguồn.
--
-- Không cần cài đặt thêm gì.
--
-- Cách chạy: mở file này trong BigQuery Console, bôi đen từng câu SQL rồi bấm Run (chạy từng câu, không chạy cả file một lần).
-- Thay `<GCP_PROJECT>` bằng project của lớp.

-- Phần 1. Đếm và tìm id bị xóa
--
-- So số dòng của dimension với số id xuất hiện ở lần sync cuối. Rồi tạo bảng `deleted_product_ids` gồm id có trong Bronze nhưng không còn xuất hiện ở lần sync cuối (dùng CTE `last_seen`, không dùng subquery).

-- TODO: đếm dòng của dim_products_t1 và số id ở lần sync cuối của Bronze products
    WITH original as (
            SELECT COUNT(*) as row_count
            FROM `cybersoft-511617.stylehub_silver.dim_products_t1` 
    ),

    compare as (
            SELECT MAX(_airbyte_extracted_at) as time_compare
            FROM `cybersoft-511617.stylehub_airbyte_bronze.products` 
    ),
    last_sync as (
        SELECT COUNT(DISTINCT(id)) as id_count
        FROM `cybersoft-511617.stylehub_airbyte_bronze.products` as ab
        CROSS JOIN compare c 
        WHERE ab._airbyte_extracted_at >= TIMESTAMP_SUB(c.time_compare, INTERVAL 10 MINUTE)
    )

    SELECT l.id_count as source_count,
            o.row_count as dim_count
    FROM last_sync as l
    CROSS JOIN original o;

-- TODO: CREATE OR REPLACE TABLE deleted_product_ids
CREATE OR REPLACE TABLE `cybersoft-511617.stylehub_silver.deleted_product_ids` AS 
    WITH last_seen as (
        SELECT id,
               MAX(_airbyte_extracted_at) as last_extracted
        FROM `cybersoft-511617.stylehub_airbyte_bronze.products` 
        GROUP BY id
    ),
        last_extracted_at as (
            SELECT MAX(_airbyte_extracted_at) as time_compare
            FROM `cybersoft-511617.stylehub_airbyte_bronze.products`            
        )
    SELECT s.id as product_id, s.last_extracted as deleted_at
    FROM last_seen as s
    CROSS JOIN last_extracted_at as e   
    WHERE s.last_extracted < TIMESTAMP_SUB(e.time_compare, INTERVAL 10 MINUTE);


-- Phần 2. Thêm cột xóa mềm và đánh dấu
--
-- Thêm hai cột `is_deleted` (BOOL) và `deleted_at` (TIMESTAMP) vào `dim_products_t1`.
-- Đặt `is_deleted = FALSE` cho mọi dòng, rồi đặt `TRUE` và `deleted_at` cho id trong `deleted_product_ids`.

-- TODO: ALTER TABLE dim_products_t1 ADD COLUMN ...
    ALTER TABLE `cybersoft-511617.stylehub_silver.dim_products_t1` 
    ADD COLUMN IF NOT EXISTS is_deleted BOOL,
    ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMP;

-- TODO: UPDATE đặt is_deleted = FALSE cho mọi dòng
    UPDATE `cybersoft-511617.stylehub_silver.dim_products_t1`
    SET is_deleted = FALSE,
        deleted_at = NULL
    WHERE TRUE;

-- TODO: UPDATE đặt is_deleted = TRUE, deleted_at cho id đã bị xóa
    UPDATE `cybersoft-511617.stylehub_silver.dim_products_t1` AS t
    SET t.is_deleted = TRUE,
        t.deleted_at = s.deleted_at
    FROM `cybersoft-511617.stylehub_silver.deleted_product_ids` AS s
    WHERE t.product_id = s.product_id;
-- Phần 3. Kiểm tra đơn cũ vẫn nối được
--
-- Đếm số sản phẩm, số dòng đơn, doanh thu theo `is_deleted`. Đơn của sản phẩm đã xóa vẫn phải còn trong `fact_order_items`.

-- TODO: LEFT JOIN fact_order_items với dim_products_t1, GROUP BY is_deleted
    SELECT d.is_deleted,
            COUNT(DISTINCT(f.product_id)) as product_count,
            COUNT(*) as row_count,
            SUM(f.amount) as revenue
    FROM `cybersoft-511617.stylehub_silver.fact_order_items` as f
    LEFT JOIN `cybersoft-511617.stylehub_silver.dim_products_t1` as d
        ON f.product_id = d.product_id
    GROUP BY d.is_deleted;

-- Kết quả (07/11): source_count = 29,312, dim_count = 29,203.
-- Tổng id Bronze = id ở lần sync cuối = 29,312 → nguồn chưa xóa sản phẩm nào,
-- nên deleted_product_ids có 0 dòng. Dim thiếu 109 sản phẩm mới vì chưa build lại.

-- Phần 4. Trả lời ngắn (viết câu trả lời ngay dưới các câu hỏi)
--
-- 1. Vì sao đánh dấu xóa mềm thay vì xóa dòng khỏi `dim_products_t1`?
-- Nếu xóa dòng khỏi dim, các đơn cũ trong fact vẫn còn nhưng JOIN không ra thông tin sản phẩm
-- (tên, category, brand, giá vốn), nên báo cáo theo thuộc tính sản phẩm và lợi nhuận sẽ bị sai hoặc thiếu.
-- Các đơn đó rơi vào nhóm NULL, không phân biệt được là do lỗi dữ liệu (dim chưa refresh) hay do sản phẩm bị xóa ở nguồn.
-- => Xóa mềm giữ lại lịch sử: sản phẩm đã ngừng bán nhưng các đơn cũ vẫn JOIN được đầy đủ.
-- 2. Nếu một id từng bị đánh dấu xóa rồi xuất hiện lại ở nguồn, cần xử lý thế nào?
-- Khi update lại thì is_deleted sẽ thành FALSE
-- Đặt lại is_deleted = FALSE và deleted_at = NULL, vì sản phẩm đang tồn tại ở nguồn.
-- Giữ deleted_at cũ sẽ gây mâu thuẫn: "chưa bị xóa" nhưng lại có ngày xóa.
-- Pipeline hiện tại tự xử lý được: bước 1 reset mọi dòng về FALSE / NULL,
-- id đã xuất hiện lại không còn trong deleted_product_ids (vì có trong lần sync cuối)
-- nên bước 2 không đánh dấu lại nó → pipeline idempotent, chạy lại bao nhiêu lần cũng đúng.
-- Hạn chế: dim_products_t1 là SCD Type 1 (ghi đè) nên mất dấu vết "từng bị xóa".
-- Nếu cần giữ lịch sử đó thì dùng SCD Type 2 (mỗi trạng thái một dòng, có valid_from / valid_to)
-- hoặc một bảng log riêng ghi lại các sự kiện xóa / khôi phục.
