-- BTVN Buổi 8: tổng revenue của bảng Gold phải khớp tổng amount tính lại từ Silver
-- (fact_order_items nối fact_orders, cùng rule bỏ đơn Cancelled và Returned).
-- Test trả về dòng nào thì dòng đó là chỗ hai con số lệch nhau. 0 dòng là đạt.
--
-- Kết quả chạy: test từng FAIL (1 dòng, gold_revenue > silver_revenue) khi model Gold lọc
-- `not in ('Cancelled')` mà quên 'Returned', nên Gold cộng thêm doanh thu đơn Returned;
-- đã sửa lại filter `not in ('Cancelled','Returned')` và chạy lại thì test PASS.

with gold as (
    select sum(revenue) as gold_revenue
    from {{ ref('gold_revenue_by_month_category') }}
),

silver as (
    select sum(i.amount) as silver_revenue
    from {{ ref('fact_order_items') }} as i
    join {{ ref('fact_orders') }} as o
        on i.order_id = o.order_id
    where o.order_status not in ('Cancelled', 'Returned')
)

select
    g.gold_revenue,
    s.silver_revenue,
    g.gold_revenue - s.silver_revenue as diff
from gold as g
cross join silver as s
-- so sánh có dung sai nhỏ vì amount là số thực (FLOAT64), cộng theo thứ tự khác nhau có thể lệch vài số lẻ
where abs(coalesce(g.gold_revenue, 0) - coalesce(s.silver_revenue, 0)) > 0.01
