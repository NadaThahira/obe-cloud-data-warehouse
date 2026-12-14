{{
  config(
    materialized='view'
  )
}}

SELECT
    m.program_studi,
    m.angkatan,
    COUNT(f.mahasiswa_key) AS total_mahasiswa_angkatan,
    COUNTIF(sa.is_lulus = TRUE) AS total_lulusan,
    COUNTIF(sa.is_lulus = TRUE AND f.masa_studi_semester <= 8) AS lulus_tepat_waktu,
    ROUND(
        SAFE_DIVIDE(
            COUNTIF(sa.is_lulus = TRUE AND f.masa_studi_semester <= 8),
            COUNT(f.mahasiswa_key)
        ) * 100,
        2
    ) AS persentase_kelulusan_tepat_waktu,
    ROUND(AVG(f.masa_studi_semester), 2) AS rata_rata_masa_studi_semester
FROM {{ ref('fact_kelulusan') }} f
INNER JOIN {{ ref('dim_mahasiswa') }} m
    ON f.mahasiswa_key = m.mahasiswa_key
INNER JOIN {{ ref('dim_status_akademik') }} sa
    ON f.status_akhir_key = sa.status_key
GROUP BY
    m.program_studi,
    m.angkatan
