{{
  config(
    materialized='table',
    cluster_by=['semester_masuk_key', 'status_akhir_key']
  )
}}

WITH base_mahasiswa AS (
    SELECT * FROM {{ ref('dim_mahasiswa') }}
),

staging_kelulusan AS (
    SELECT * FROM {{ source('staging', 'stg_mahasiswa_kelulusan') }}
)

SELECT
    m.mahasiswa_key,
    COALESCE(sa.status_key, 0) AS status_akhir_key,
    COALESCE(CAST(FORMAT_DATE('%Y%m%d', stg.tanggal_masuk) AS INT64), 0) AS tanggal_masuk_key,
    COALESCE(CAST(FORMAT_DATE('%Y%m%d', stg.tanggal_keluar) AS INT64), 0) AS tanggal_keluar_key,
    COALESCE(sm.semester_key, 0) AS semester_masuk_key,
    COALESCE(sk.semester_key, 0) AS semester_keluar_key,
    CASE
        WHEN sa.kode_status_sumber = 'GRADUATED'
        THEN (sk.nomor_urut - sm.nomor_urut) + 1
        ELSE NULL
    END AS masa_studi_semester,
    CASE
        WHEN sa.kode_status_sumber = 'GRADUATED' THEN stg.ipk
        ELSE NULL
    END AS ipk_akhir,
    stg.predikat_yudisium
FROM base_mahasiswa m
LEFT JOIN staging_kelulusan stg
    ON m.nim = stg.nim
LEFT JOIN {{ ref('dim_status_akademik') }} sa
    ON stg.status = sa.kode_status_sumber
LEFT JOIN {{ ref('dim_semester') }} sm
    ON stg.kode_semester_masuk = sm.kode_semester
LEFT JOIN {{ ref('dim_semester') }} sk
    ON stg.kode_semester_keluar = sk.kode_semester
