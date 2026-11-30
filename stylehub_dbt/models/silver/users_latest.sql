{{ config(materialized='ephemeral') }}

-- Bản mới nhất của mỗi người dùng. Snapshot đọc model này thay vì đọc source trực tiếp.
with ranked as (
    select
        *,
        {{ latest_rank() }} as rn
    from {{ source('stylehub_bronze', 'users') }}
)

select
    id,
    first_name,
    last_name,
    email,
    age,
    gender,
    country,
    state,
    city,
    street_address,
    postal_code,
    latitude,
    longitude,
    traffic_source,
    updated_at
from ranked
where rn = 1
