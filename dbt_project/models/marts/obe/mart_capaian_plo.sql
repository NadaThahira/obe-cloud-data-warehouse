{{
  config(
    materialized='view'
  )
}}

SELECT
    m.program_studi,
    m.angkatan,
    p.versi_kurikulum,
    p.kode_plo,
    s.kode_semester,
    COUNT(f.mahasiswa_key) AS jumlah_mahasiswa_dinilai,
    ROUND(AVG(f.nilai_capaian_plo), 2) AS rata_rata_skor_plo,
    ROUND(
        SAFE_DIVIDE(
            COUNTIF(f.is_tercapai = TRUE),
            COUNT(f.mahasiswa_key)
        ) * 100,
        2
    ) AS persentase_ketercapaian_plo
FROM {{ ref('fact_capaian_plo') }} f
INNER JOIN {{ ref('dim_mahasiswa') }} m
    ON f.mahasiswa_key = m.mahasiswa_key
INNER JOIN {{ ref('dim_plo') }} p
    ON f.plo_key = p.plo_key
INNER JOIN {{ ref('dim_semester') }} s
    ON f.semester_key = s.semester_key
GROUP BY
    m.program_studi,
    m.angkatan,
    p.versi_kurikulum,
    p.kode_plo,
    s.kode_semester
