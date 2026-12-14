# Menjinakkan Data Akademik yang Tidak Sempurna: Membangun Modern Data Warehouse Berbasis BigQuery, Python, dan dbt untuk Analisis OBE

![Stack](https://img.shields.io/badge/Cloud_DW-Google_BigQuery-4285F4?logo=googlecloud&logoColor=white)
![Transform](https://img.shields.io/badge/Transform-dbt-FF694B?logo=dbt&logoColor=white)
![Ingest](https://img.shields.io/badge/Extract_%26_Load-Python_Pandas-3776AB?logo=python&logoColor=white)

Data mentah di dunia nyata jarang hadir dalam kondisi rapi dan siap olah. Pengalaman merancang Data Warehouse untuk pemantauan Outcome-Based Education (OBE) pada Program Studi S1 Sains Data Universitas Telkom membuktikan kondisi tersebut secara langsung. File sumber berformat Excel yang diekspor dari sistem akademik menyimpan berbagai kejanggalan struktural. Pada file Data Pengambilan Mata Kuliah, kolom `STUDENTID` dan `FULLNAME` ditemukan dalam posisi tertukar. Pada lembar kerja mahasiswa tahun 2024 dan data Tugas Akhir Genap 2025/2026, nama kolom `"NIM "` mengandung spasi tersembunyi di bagian akhir. Format tanggal kelulusan pun tercampur antara teks `dd-mm-yyyy` dan tipe tanggal bawaan Excel.

Kebutuhan analisis Ketua Program Studi (Kaprodi) tetap menuntut akurasi tinggi di tengah kondisi data sumber yang beragam. Kaprodi memerlukan pemantauan terhadap lima indikator kinerja utama (KPI), meliputi tingkat ketercapaian Program Learning Outcome (PLO), tingkat kelulusan tepat waktu maksimal delapan semester, distribusi status akademik mahasiswa, rata-rata waktu penyelesaian studi, serta rata-rata lama pengerjaan Tugas Akhir. Seluruh pertanyaan bisnis tersebut membutuhkan fondasi penyimpanan analitis yang terintegrasi melalui arsitektur Data Warehouse modern.

---

## Daftar Isi

1. [Cloud Data Warehouse dan Pergeseran dari ETL ke ELT](#1-cloud-data-warehouse-dan-pergeseran-dari-etl-ke-elt)
2. [Physical Design dan Implementasi Model Dimensional](#2-physical-design-dan-implementasi-model-dimensional)
3. [Data Mart Development](#3-data-mart-development)
4. [Struktur Repositori](#4-struktur-repositori)
5. [Referensi](#referensi)

---

## 1. Cloud Data Warehouse dan Pergeseran dari ETL ke ELT

Sistem operasional akademik dirancang untuk mencatat transaksi harian seperti pengisian nilai dan registrasi mata kuliah. Penggabungan data langsung dari sistem operasional atau file ekspor Excel sangat membebani proses analisis lintas angkatan. Data Warehouse hadir sebagai tempat penyimpanan terpusat yang mengintegrasikan berbagai sumber menjadi satu sumber kebenaran (*Single Source of Truth*).

Pendekatan tradisional menggunakan pola Extract, Transform, Load (ETL) yang membersihkan seluruh data di server terpisah sebelum masuk ke gudang data. Perkembangan komputasi awan (*cloud*) menggeser pendekatan tersebut menjadi Extract, Load, Transform (ELT). Pada pola ELT, data mentah dimuat terlebih dahulu ke dalam Cloud Data Warehouse seperti Google BigQuery, lalu proses transformasi dijalankan langsung di dalam mesin komputasi BigQuery yang berskala besar dan bersifat *serverless*.

| Aspek Pembanding | ETL Tradisional (On-Premise) | ELT Modern (Cloud Data Warehouse) |
|---|---|---|
| Lokasi Transformasi | Server atau skrip eksternal sebelum data masuk | Langsung di dalam Cloud Data Warehouse (BigQuery) |
| Skalabilitas Komputasi | Terbatas pada kapasitas CPU dan RAM server lokal | Elastis mengikuti beban kueri secara *serverless* |
| Kecepatan Muat Awal | Lebih lambat karena menunggu proses pembersihan selesai | Cepat karena data mentah langsung masuk ke area *staging* |
| Keterlacakan Data | Sulit mengaudit data mentah jika skrip transformasi berubah | Data mentah tersimpan aman di *staging* untuk diproses ulang |
| Kapan Digunakan | Data sensitif wajib disamarkan sebelum keluar jaringan lokal | Volume data terus tumbuh dan logika bisnis sering berkembang |

Implementasi proyek Data Warehouse OBE mengadopsi arsitektur hibrida yang praktis menggunakan **Python, Google BigQuery, dan dbt (data build tool)**. Skrip Python bertugas melakukan ekstraksi dan perbaikan struktural awal pada 12 file Excel sumber, seperti menghapus spasi pada nama kolom `"NIM "`, menukar kembali posisi kolom `STUDENTID` dan `FULLNAME`, serta memisahkan header kolom nilai PLO yang melebar (`(2020)PLO-1` dan `(2024)PLO-1`). Data hasil ekstraksi tersebut langsung dimuat ke dalam lapisan *staging* di Google BigQuery.

```mermaid
flowchart LR
    A[12 File Excel Sumber] -->|Extract & Basic Clean: Python| B[(BigQuery: Staging Dataset)]
    B -->|Transform & Test: dbt| C[(BigQuery: Core Dimensional Model)]
    C -->|Serve & Aggregate: dbt Marts| D[Data Mart OBE & Data Mart Kelulusan]
    D --> E[Dashboard Business Intelligence]
```

Transformasi inti dijalankan seluruhnya di dalam BigQuery menggunakan **dbt**. Pemilihan dbt memungkinkan seluruh logika bisnis ditulis dalam bentuk kode SQL yang modular, terdokumentasi, dan teruji otomatis. Penggunaan BigQuery memisahkan biaya penyimpanan dan biaya komputasi secara independen, sehingga penambahan riwayat akademik lintas angkatan tidak menurunkan kecepatan pemrosesan kueri analitis.

Berikut contoh logika Python pada tahap ekstraksi dan pemuatan (*Extract-Load*) untuk memperbaiki struktur kolom PLO yang berbentuk tabel lebar (*wide format*) menjadi format panjang (*long format*) sebelum dimuat ke tabel *staging* BigQuery (kode lengkap tersedia pada [scripts/extract_load_helper.py](scripts/extract_load_helper.py)):

```python
import pandas as pd

df_plo = pd.read_excel("PLO_Mahasiswa_2023_2025.xlsx")
df_plo.columns = df_plo.columns.str.strip()

# Mengubah format lebar (2020)PLO-1 menjadi format panjang (unpivot)
df_long = df_plo.melt(
    id_vars=["nim"],
    var_name="raw_plo",
    value_name="nilai_capaian_plo"
)

# Memisahkan versi kurikulum dan kode PLO dari nama kolom
extracted = df_long["raw_plo"].str.extract(r"\((\d{4})\)(PLO-\d+)")
df_long["versi_kurikulum"] = extracted[0]
df_long["kode_plo"] = extracted[1]

# Sel kosong tidak dimuat sebagai baris agar tidak merusak rata-rata nilai 0
df_ready = df_long.dropna(subset=["nilai_capaian_plo"])
```

Pemisahan antara sel kosong dan angka `0` pada kode di atas merupakan aturan kualitas data yang krusial. Sel kosong menandakan mahasiswa belum mengambil mata kuliah pembentuk PLO terkait, sedangkan angka `0` adalah hasil penilaian yang sah. Mengubah sel kosong menjadi angka `0` akan membuat rata-rata capaian PLO satu angkatan turun secara keliru.

---

## 2. Physical Design dan Implementasi Model Dimensional

Perancangan logis menggunakan *Star Schema* atau *Fact Constellation* belum cukup menjamin performa dan efisiensi biaya di lingkungan produksi. Tahap *Physical Design* menerjemahkan model konseptual menjadi struktur tabel fisik yang mempertimbangkan tipe data, kunci penghubung, strategi partisi, serta penanganan nilai hilang.

Proyek Data Warehouse OBE memodelkan empat proses bisnis utama ke dalam lima tabel fakta dengan tiga pola pencatatan berbeda. Tabel `fact_registrasi_mk` menggunakan pola *Transaction Fact* untuk merekam setiap pengambilan mata kuliah per semester. Tabel `fact_capaian_plo` dan `fact_status_mahasiswa` menggunakan pola *Periodic Snapshot* untuk memotret kondisi berkala setiap akhir semester. Tabel `fact_kelulusan` dan `fact_tugas_akhir` memakai pola *Accumulating Snapshot* karena kedua proses tersebut memiliki rentang waktu panjang dengan tanggal awal dan tanggal selesai yang diperbarui seiring kemajuan studi.

```mermaid
erDiagram
    dim_mahasiswa ||--o{ fact_capaian_plo : "mahasiswa_key"
    dim_mahasiswa ||--o{ fact_registrasi_mk : "mahasiswa_key"
    dim_mahasiswa ||--o{ fact_status_mahasiswa : "mahasiswa_key"
    dim_mahasiswa ||--|| fact_kelulusan : "mahasiswa_key"
    dim_mahasiswa ||--o{ fact_tugas_akhir : "mahasiswa_key"

    dim_semester ||--o{ fact_capaian_plo : "semester_key"
    dim_semester ||--o{ fact_registrasi_mk : "semester_key"
    dim_semester ||--o{ fact_status_mahasiswa : "semester_key"
    dim_semester ||--o{ fact_kelulusan : "masuk & keluar"
    dim_semester ||--o{ fact_tugas_akhir : "semester_key"

    dim_plo ||--o{ fact_capaian_plo : "plo_key"
    dim_mata_kuliah ||--o{ fact_registrasi_mk : "mata_kuliah_key"
    dim_status_akademik ||--o{ fact_status_mahasiswa : "status_key"
    dim_status_akademik ||--o{ fact_kelulusan : "status_akhir_key"
    dim_tanggal ||--o{ fact_kelulusan : "masuk & keluar"
    dim_tanggal ||--o{ fact_tugas_akhir : "registrasi & selesai"
```

Penerapan *Physical Design* pada BigQuery memiliki empat keputusan teknis utama yang menjaga keakuratan data sekaligus menekan biaya komputasi:

### Penggunaan Surrogate Key dan Penyeragaman Kode Kurikulum
Kunci bisnis (*business key*) dari sistem sumber sering berubah dan tidak seragam. Pergantian kurikulum tahun 2020 ke 2024 menyebabkan 18 mata kuliah memiliki dua kode berbeda untuk mata kuliah yang sama, misalnya Algoritma Pemrograman yang tercatat sebagai `CII1F4` dan `CDK1GAB4`. Kode `PLO-1` juga muncul pada kedua versi kurikulum dengan deskripsi kompetensi yang berbeda. Setiap tabel dimensi wajib menggunakan *surrogate key* bertipe `INT64` (seperti `mahasiswa_key`, `plo_key`, dan `mata_kuliah_key`) yang dibangkitkan saat transformasi dbt, sementara atribut `kode_mk_baru` ditambahkan pada `dim_mata_kuliah` agar mata kuliah yang diulang tidak terhitung ganda.

### Trik Baris Khusus Bernilai 0 untuk Menghindari Jebakan NULL
Perhitungan KPI *Tingkat Kelulusan Tepat Waktu* mewajibkan seluruh mahasiswa dalam satu angkatan menjadi penyebut, termasuk mahasiswa yang masih aktif berkuliah dan belum memiliki tanggal kelulusan. Pengisian `NULL` pada kolom `tanggal_keluar_key` di tabel `fact_kelulusan` akan menyebabkan baris mahasiswa aktif hilang saat digabungkan (*inner join*) dengan `dim_tanggal`, sehingga persentase kelulusan tepat waktu terlihat seolah mencapai 100 persen. Solusi fisik yang diterapkan adalah menyediakan satu baris khusus bernilai `0` pada `dim_tanggal` dan `dim_semester` untuk merepresentasikan kondisi "belum terjadi atau tidak berlaku".

### Penanganan Semester Antara dan Kasus Orphan Records
Batas masa tempuh studi normal adalah delapan semester berdasarkan selisih `nomor_urut` pada `dim_semester`. Kehadiran Semester Antara (semester pendek) tidak boleh menambah hitungan masa studi mahasiswa. Desain fisik `dim_semester` menetapkan bahwa baris Semester Antara memakai `nomor_urut` yang sama dengan semester genap sebelumnya. Pada kasus pencocokan data PLO tahun 2023, ditemukan 14 NIM yang tidak terdaftar pada master data mahasiswa (*orphan records*). Baris bermasalah tersebut ditahan agar tidak masuk ke `fact_capaian_plo` dan dicatat ke dalam log audit dbt untuk dikonfirmasi kepada pengelola program studi.

### Optimasi Penyimpanan Kolumnar dengan Partitioning dan Clustering
BigQuery menyimpan data dalam format kolumnar dan menghitung biaya berdasarkan jumlah *byte* yang dipindai oleh kueri (*bytes scanned*). Penggunaan indeks B-Tree konvensional tidak berlaku pada arsitektur ini. Optimasi fisik dilakukan dengan menerapkan *Integer Range Partitioning* berdasarkan `semester_key` dan *Clustering* berdasarkan `mahasiswa_key` atau `plo_key`.

Implementasi model fisik tabel `fact_kelulusan` pada dbt untuk target BigQuery tersedia pada [dbt_project/models/warehouse/fact_kelulusan.sql](dbt_project/models/warehouse/fact_kelulusan.sql):

```sql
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
```

Penggunaan `NULL` pada kolom pengukuran `masa_studi_semester` dan `ipk_akhir` untuk mahasiswa yang belum lulus disengaja agar fungsi agregasi `AVG()` di SQL otomatis mengabaikan mahasiswa aktif tanpa menghilangkan baris mereka dari tabel fakta.

---

## 3. Data Mart Development

Menyajikan seluruh tabel fakta dan dimensi mentah secara langsung kepada pengguna akhir atau analis Business Intelligence (BI) sering memicu kesalahan tafsir metrik. Setiap divisi membutuhkan sudut pandang data yang terfokus, ringkas, dan menggunakan istilah bisnis yang seragam. Data Mart berfungsi sebagai lapisan penyajian yang memisahkan kompleksitas skema gudang data inti menjadi domain analisis yang spesifik.

Arsitektur Data Warehouse OBE menerapkan pendekatan **Dependent Data Mart** berbasis **Single Dimensional Data Store (DDS)**. Seluruh sumber data dibersihkan dan diintegrasikan terlebih dahulu di lapisan inti (`core`), lalu dipecah menjadi dua Data Mart yang terhubung melalui *conformed dimensions* (`dim_mahasiswa` dan `dim_semester`). Pendekatan ini mencegah munculnya *data silo* atau ketidakkonsistenan angka antar bagian seperti yang sering terjadi pada *Independent Data Mart*.

| Nama Data Mart | Tabel Fakta Pembentuk | Dimensi Pendukung | Fokus Analisis Bisnis |
|---|---|---|---|
| Data Mart Capaian Pembelajaran (OBE) | `fact_capaian_plo`, `fact_registrasi_mk` | `dim_mahasiswa`, `dim_semester`, `dim_plo`, `dim_mata_kuliah` | Rata-rata skor PLO, proporsi kelulusan PLO, dan riwayat beban SKS mata kuliah |
| Data Mart Kelulusan dan Status Studi | `fact_status_mahasiswa`, `fact_kelulusan`, `fact_tugas_akhir` | `dim_mahasiswa`, `dim_semester`, `dim_tanggal`, `dim_status_akademik` | Kelulusan tepat waktu (maksimal 8 semester), distribusi status akademik, dan durasi Tugas Akhir |

Pemanfaatan *role-playing dimension* pada `dim_tanggal` dan `dim_semester` membuat struktur Data Mart tetap ramping. Satu tabel `dim_tanggal` melayani dua peran sekaligus pada `fact_kelulusan` (`tanggal_masuk_key` dan `tanggal_keluar_key`) serta dua peran pada `fact_tugas_akhir` (`tanggal_registrasi_key` dan `tanggal_selesai_key`) tanpa perlu menggandakan tabel dimensi di BigQuery.

Lapisan Data Mart pada dbt umumnya dimaterialisasi sebagai **View** atau **Materialized View** di BigQuery. Penggunaan *View* memastikan dashboard BI selalu membaca data terbaru dari tabel fakta tanpa menambah biaya penyimpanan, sedangkan *Materialized View* dipilih apabila kueri agregasi dashboard dijalankan berulang kali dengan pola yang sama.

Implementasi SQL pada lapisan Data Mart untuk menyajikan KPI Tingkat Kelulusan Tepat Waktu dan KPI Capaian PLO tersedia pada [dbt_project/models/marts/kelulusan/mart_kelulusan_angkatan.sql](dbt_project/models/marts/kelulusan/mart_kelulusan_angkatan.sql) dan [dbt_project/models/marts/obe/mart_capaian_plo.sql](dbt_project/models/marts/obe/mart_capaian_plo.sql):

```sql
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
```

Penggunaan `SAFE_DIVIDE` melindungi kueri dari galat pembagian nol apabila terdapat angkatan baru yang belum memiliki data lengkap. Desain Data Mart ini juga telah disiapkan untuk kondisi *cohort gap* pada dataset saat ini, di mana data kelulusan baru tersedia untuk angkatan 2021 hingga 2022 sementara data PLO berasal dari angkatan 2023 hingga 2025. Ketika data kelulusan angkatan 2023 tersedia pada periode mendatang, analisis korelasi antara capaian PLO dan kecepatan lulus dapat langsung berjalan melalui `mahasiswa_key` tanpa mengubah struktur tabel yang sudah dibangun.

---

## 4. Struktur Repositori

```text
.
├── README.md
├── scripts/
│   └── extract_load_helper.py
└── dbt_project/
    └── models/
        ├── warehouse/
        │   └── fact_kelulusan.sql
        └── marts/
            ├── kelulusan/
            │   └── mart_kelulusan_angkatan.sql
            └── obe/
                └── mart_capaian_plo.sql
```

---

## Penutup

Pembangunan Data Warehouse modern menuntut keseimbangan antara pemahaman aturan bisnis dan ketelitian rekayasa data. Kombinasi **Python** untuk menjinakkan struktur file sumber yang tidak seragam, **Google BigQuery** sebagai penyimpanan kolumnar yang elastis, serta **dbt** untuk mengelola transformasi dan pengujian kualitas data secara modular mampu mengubah data akademik mentah menjadi Data Mart yang andal. Pengalaman menangani anomali nyata seperti kolom tertukar, penyebut KPI yang hilang akibat `NULL`, hingga perubahan kode kurikulum menjadi bukti bahwa kualitas arsitektur analitis ditentukan oleh ketepatan keputusan desain pada setiap lapisannya.

---

## Referensi

1. Kimball, R., & Ross, M. (2013). *The Data Warehouse Toolkit: The Definitive Guide to Dimensional Modeling* (3rd ed.). John Wiley & Sons.
2. Reis, J., & Housley, M. (2022). *Fundamentals of Data Engineering: Plan and Build Robust Data Systems*. O'Reilly Media.
3. Kleppmann, M. (2017). *Designing Data-Intensive Applications: The Big Ideas Behind Reliable, Scalable, and Maintainable Systems*. O'Reilly Media.
4. Google Cloud. (2026). *BigQuery Documentation: Introduction to Partitioned and Clustered Tables*. Diakses dari https://cloud.google.com/bigquery/docs/
5. dbt Labs. (2026). *dbt Best Practices: How We Structure Our dbt Projects (Staging, Intermediate, and Marts)*. Diakses dari https://docs.getdbt.com/best-practices/
6. Universitas Telkom. (2026). *Peraturan Universitas Telkom Nomor PU.011/AKD01/AKD-BPA/2026 tentang Pedoman Akademik Universitas Telkom*.
