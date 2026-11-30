{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key='order_item_key'
) }}

-- Mỗi PHIÊN BẢN của món hàng một dòng, không ghi đè (giống fact_orders).
-- Một phiên bản được nhận diện bởi id + created_at + updated_at của nguồn:
-- sửa sale_price / quantity ở nguồn thì updated_at đổi -> sinh order_item_key mới -> thêm dòng mới.
with keyed as (
    select
        s.*,
        {{ dbt_utils.generate_surrogate_key(['id', 'created_at', 'updated_at']) }} as order_item_key
    from {{ source('stylehub_bronze', 'order_items') }} as s
    {% if is_incremental() %}
    -- Chỉ đọc các dòng mới đến Bronze kể từ lần chạy trước.
    -- Dùng >= để không sót dòng cùng timestamp; dòng đọc lại sẽ được merge theo order_item_key nên không nhân đôi.
    where s._airbyte_extracted_at >= (select max(ingested_at) from {{ this }})
    {% endif %}
),

-- Dedup trong lô: cùng một phiên bản có thể bị Airbyte nạp nhiều lần
ranked as (
    select
        *,
        {{ latest_rank('order_item_key') }} as rn
    from keyed
),

items as (
    select
        order_item_key,
        id as order_item_id,
        order_id,
        product_id,
        sale_price,
        quantity,
        amount,
        created_at,
        updated_at,
        _airbyte_extracted_at as ingested_at
    from ranked
    where rn = 1
),

-- fact_orders giữ mỗi phiên bản của đơn một dòng -> lấy bản mới nhất để không fan-out khi JOIN
orders_ranked as (
    select
        *,
        row_number() over (
            partition by order_id
            order by updated_at desc, ingested_at desc
        ) as rn
    from {{ ref('fact_orders') }}
),

latest_orders as (
    select * from orders_ranked
    where rn = 1
)

select
    i.order_item_key,
    i.order_item_id,
    i.order_id,
    i.product_id,
    o.user_id,
    o.order_status,
    o.order_date,
    i.sale_price,
    i.quantity,
    i.amount,
    p.cost * i.quantity as total_cost,
    i.created_at,
    i.updated_at,
    i.ingested_at
from items as i
join latest_orders as o
    on i.order_id = o.order_id
left join {{ ref('dim_products_type2') }} as p
    on i.product_id = p.product_id
    and o.order_date >= date(p.valid_from)
    -- phiên bản hiện tại có valid_to = NULL
    and (p.valid_to is null or o.order_date < date(p.valid_to))
