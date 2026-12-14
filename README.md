# Data Warehouse OBE Berbasis BigQuery, Python, dan dbt

![Stack](https://img.shields.io/badge/Cloud_DW-Google_BigQuery-4285F4?logo=googlecloud&logoColor=white)
![Transform](https://img.shields.io/badge/Transform-dbt-FF694B?logo=dbt&logoColor=white)
![Ingest](https://img.shields.io/badge/Extract_%26_Load-Python_Pandas-3776AB?logo=python&logoColor=white)

Setiap semester, aktivitas akademik di perguruan tinggi menghasilkan catatan data dari berbagai proses, mulai dari registrasi kuliah, penilaian mata kuliah, hingga penyelesaian tugas akhir. Catatan tersebut menjadi dasar bagi perguruan tinggi untuk memantau capaian pembelajaran dan perkembangan studi mahasiswa secara berkala. Data hasil ekspor dari sistem operasional kampus umumnya tersimpan dengan format dan struktur yang berbeda antarfile.

Perbedaan struktur tersebut terlihat pada 12 file Excel sumber dalam proyek Data Warehouse pemantauan Outcome-Based Education (OBE) Program Studi S1 Sains Data Universitas Telkom. Pada file Data Pengambilan Mata Kuliah, posisi kolom `STUDENTID` dan `FULLNAME` tertukar. Pada lembar kerja mahasiswa tahun 2024 dan data Tugas Akhir Genap 2025/2026, nama kolom `"NIM "` masih memiliki spasi di bagian akhir. Format tanggal kelulusan juga tercampur antara teks `dd-mm-yyyy` dan format tanggal bawaan Excel.

Data dari 12 file tersebut menjadi bahan utama bagi Ketua Program Studi (Kaprodi) untuk memantau lima indikator kinerja utama (KPI). Kelima KPI itu meliputi tingkat ketercapaian Program Learning Outcome (PLO), kelulusan tepat waktu maksimal delapan semester, distribusi status akademik mahasiswa, rata-rata masa studi, dan rata-rata lama pengerjaan Tugas Akhir. Seluruh data sumber digabungkan dan diseragamkan ke dalam satu Data Warehouse agar hasil perhitungannya konsisten.

---

## Daftar Isi

1. [Cloud Data Warehouse dan Pergeseran dari ETL ke ELT](#1-cloud-data-warehouse-dan-pergeseran-dari-etl-ke-elt)
2. [Physical Design dan Implementasi Model Dimensional](#2-physical-design-dan-implementasi-model-dimensional)
3. [Data Mart Development](#3-data-mart-development)
4. [Struktur Repositori](#4-struktur-repositori)
5. [Referensi](#referensi)

---

## 1. Cloud Data Warehouse dan Pergeseran dari ETL ke ELT

Sistem informasi di lingkungan kampus umumnya dibangun untuk menangani transaksi harian, seperti pencatatan nilai dan registrasi mata kuliah. Struktur data operasional semacam itu kurang efisien untuk analisis lintas angkatan, terlebih saat harus menggabungkan banyak file Excel secara manual. Data Warehouse mengatasi keterbatasan tersebut dengan menyatukan seluruh sumber data ke dalam satu penyimpanan terpusat (*Single Source of Truth*).

Sebelumnya, integrasi data banyak memakai pola Extract, Transform, Load (ETL). Di pola ETL, data dibersihkan di server terpisah sebelum masuk ke Data Warehouse. Perkembangan layanan *cloud* menggeser pola tersebut ke Extract, Load, Transform (ELT). Data mentah langsung dimuat ke Cloud Data Warehouse seperti Google BigQuery, lalu transformasinya dijalankan langsung di dalam BigQuery secara *serverless*.

| Aspek Pembanding | ETL Tradisional (On-Premise) | ELT Modern (Cloud Data Warehouse) |
|---|---|---|
| Lokasi Transformasi | Server atau skrip eksternal sebelum data masuk | Langsung di dalam Cloud Data Warehouse (BigQuery) |
| Skalabilitas Komputasi | Terbatas pada kapasitas CPU dan RAM server lokal | Otomatis mengikuti beban kueri (*serverless*) |
| Kecepatan Muat Awal | Lebih lambat karena menunggu proses pembersihan selesai | Lebih cepat karena data mentah langsung masuk ke *staging* |
| Keterlacakan Data | Sulit mengaudit data mentah jika skrip transformasi berubah | Data mentah tetap tersimpan di *staging* untuk diproses ulang |
| Kapan Digunakan | Data sensitif harus disamarkan sebelum keluar dari jaringan lokal | Volume data terus bertambah dan aturan bisnis sering berubah |

Arsitektur Data Warehouse OBE ini memadukan **Python, Google BigQuery, dan dbt (data build tool)**. Python mengekstrak 12 file Excel sekaligus membereskan struktur dasarnya, seperti menghapus spasi pada kolom `"NIM "`, menukar kembali `STUDENTID` dan `FULLNAME`, serta memisahkan kolom nilai PLO yang melebar (`(2020)PLO-1` dan `(2024)PLO-1`). Hasil ekstraksi langsung dimuat ke dataset *staging* di Google BigQuery.

```mermaid
flowchart LR
    A[12 File Excel Sumber] -->|Extract & Basic Clean: Python| B[(BigQuery: Staging Dataset)]
    B -->|Transform & Test: dbt| C[(BigQuery: Core Dimensional Model)]
    C -->|Serve & Aggregate: dbt Marts| D[Data Mart OBE & Data Mart Kelulusan]
    D --> E[Dashboard Business Intelligence]
```

Transformasi inti dijalankan seluruhnya di BigQuery menggunakan **dbt**. Aturan bisnis ditulis dalam file SQL yang terstruktur, terdokumentasi, dan bisa diuji otomatis. BigQuery juga memisahkan biaya penyimpanan dan komputasi, jadi penambahan riwayat data mahasiswa lintas angkatan tidak memperlambat jalannya kueri.

Berikut contoh skrip Python pada tahap *Extract-Load* untuk mengubah kolom PLO dari format lebar (*wide format*) menjadi format panjang (*long format*) sebelum masuk ke tabel *staging* BigQuery (kode lengkap ada di [scripts/extract_load_helper.py](scripts/extract_load_helper.py)):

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

Kode di atas membedakan sel kosong dan angka `0`. Sel kosong menandakan mahasiswa belum mengambil mata kuliah pembentuk PLO terkait, sedangkan angka `0` tercatat sebagai nilai asli mahasiswa. Mengubah sel kosong menjadi angka `0` akan membuat rata-rata capaian PLO satu angkatan ikut turun karena mahasiswa yang belum dinilai ikut dihitung bernilai nol.

---

## 2. Physical Design dan Implementasi Model Dimensional

Pemodelan dimensional seperti *Star Schema* atau *Fact Constellation* menghasilkan rancangan logis yang memetakan hubungan antara tabel fakta dan tabel dimensi. Rancangan logis tersebut belum mencakup pengaturan teknis penyimpanan di BigQuery, seperti tipe data kolom dan pembagian partisi. Tahap *Physical Design* melengkapi rancangan itu ke dalam bentuk tabel fisik dengan menentukan tipe data, kunci penghubung, partisi, serta penanganan nilai `NULL`.

Pada implementasi Data Warehouse OBE, rancangan dimensional tersebut memetakan empat proses bisnis utama ke lima tabel fakta dengan tiga pola pencatatan. Tabel `fact_registrasi_mk` memakai pola *Transaction Fact* untuk mencatat setiap pengambilan mata kuliah per semester. Tabel `fact_capaian_plo` dan `fact_status_mahasiswa` memakai pola *Periodic Snapshot* untuk mencatat kondisi mahasiswa setiap akhir semester. Proses yang berjalan panjang, seperti kelulusan dan tugas akhir, dicatat pada `fact_kelulusan` dan `fact_tugas_akhir` dengan pola *Accumulating Snapshot* karena tanggal selesainya terus diperbarui mengikuti perkembangan studi.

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

Pada tahap *Physical Design* di BigQuery, ada empat keputusan teknis yang diterapkan:

### Penggunaan Surrogate Key dan Penyeragaman Kode Kurikulum
Kunci bisnis (*business key*) dari sistem sumber bisa berubah sewaktu-waktu. Perubahan kurikulum tahun 2020 ke 2024 membuat 18 mata kuliah memiliki dua kode berbeda untuk mata kuliah yang sama, misalnya Algoritma Pemrograman yang tercatat sebagai `CII1F4` dan `CDK1GAB4`. Kode `PLO-1` juga muncul di kedua kurikulum dengan deskripsi kompetensi yang berbeda. Setiap tabel dimensi memakai *surrogate key* bertipe `INT64` (`mahasiswa_key`, `plo_key`, `mata_kuliah_key`) yang dibuat saat transformasi dbt untuk mengatasi perubahan tersebut. Kolom `kode_mk_baru` juga ditambahkan di `dim_mata_kuliah` supaya mata kuliah yang diulang tidak terhitung dua kali.

### Baris Khusus Bernilai 0 untuk Mengatasi Nilai NULL
KPI *Tingkat Kelulusan Tepat Waktu* memakai jumlah seluruh mahasiswa dalam satu angkatan sebagai penyebut, termasuk mahasiswa aktif yang belum memiliki tanggal keluar. Pengisian `NULL` pada `tanggal_keluar_key` di `fact_kelulusan` membuat baris mahasiswa aktif terbuang saat di-*inner join* dengan `dim_tanggal` sehingga persentase kelulusan tepat waktu terbaca 100 persen. Solusinya, `dim_tanggal` dan `dim_semester` diberi satu baris khusus bernilai `0` untuk menandai status "belum terjadi atau tidak berlaku".

### Penanganan Semester Antara dan Data Tanpa Induk (Orphan Records)
Batas masa studi normal adalah delapan semester, dihitung dari selisih `nomor_urut` pada `dim_semester`. Semester Antara (semester pendek) tidak boleh menambah hitungan masa studi, sehingga barisnya memakai `nomor_urut` yang sama dengan semester genap sebelumnya. Pada data PLO tahun 2023 juga ditemukan 14 NIM yang tidak terdaftar di master data mahasiswa (*orphan records*). Baris tersebut disaring agar tidak masuk ke `fact_capaian_plo`, lalu dicatat ke log audit dbt untuk dicek bersama pengelola program studi.

### Optimasi Penyimpanan Per Kolom dengan Partitioning dan Clustering
BigQuery menyimpan data per kolom dan menghitung biaya berdasarkan jumlah *byte* yang dipindai (*bytes scanned*). Indeks B-Tree tidak berlaku di arsitektur ini. Optimasi dilakukan dengan *Integer Range Partitioning* pada `semester_key` dan *Clustering* pada `mahasiswa_key` atau `plo_key`.

Implementasi tabel fisik `fact_kelulusan` di dbt ada di [dbt_project/models/warehouse/fact_kelulusan.sql](dbt_project/models/warehouse/fact_kelulusan.sql):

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

Kolom `masa_studi_semester` dan `ipk_akhir` sengaja dibiarkan `NULL` bagi mahasiswa yang belum lulus. Pengaturan tersebut membuat fungsi `AVG()` di SQL otomatis melewati mahasiswa aktif tanpa menghapus baris mereka dari tabel fakta.

---

## 3. Data Mart Development

Setiap bagian di kampus membutuhkan informasi data yang berbeda. Tim kurikulum memantau capaian pembelajaran, sedangkan pengelola program studi memantau status studi dan kelulusan mahasiswa. Data Mart mengelompokkan tabel-tabel dari skema inti ke dalam tabel ringkas agar setiap bagian memakai definisi metrik yang sama.

Arsitektur ini memakai pendekatan **Dependent Data Mart** berbasis **Single Dimensional Data Store (DDS)**. Skema inti (`core`) membersihkan dan menggabungkan seluruh data terlebih dahulu, lalu membaginya ke dua Data Mart yang terhubung lewat *conformed dimensions* (`dim_mahasiswa` dan `dim_semester`). Pola ini menghindari perbedaan angka antarbagian seperti yang sering terjadi pada *Independent Data Mart*.

| Nama Data Mart | Tabel Fakta Pembentuk | Dimensi Pendukung | Fokus Analisis Bisnis |
|---|---|---|---|
| Data Mart Capaian Pembelajaran (OBE) | `fact_capaian_plo`, `fact_registrasi_mk` | `dim_mahasiswa`, `dim_semester`, `dim_plo`, `dim_mata_kuliah` | Rata-rata skor PLO, proporsi kelulusan PLO, dan riwayat beban SKS mata kuliah |
| Data Mart Kelulusan dan Status Studi | `fact_status_mahasiswa`, `fact_kelulusan`, `fact_tugas_akhir` | `dim_mahasiswa`, `dim_semester`, `dim_tanggal`, `dim_status_akademik` | Kelulusan tepat waktu (maksimal 8 semester), distribusi status akademik, dan durasi Tugas Akhir |

Penggunaan *role-playing dimension* pada `dim_tanggal` dan `dim_semester` membuat jumlah tabel tetap ringkas. Satu tabel `dim_tanggal` bisa dipakai untuk dua kolom tanggal sekaligus di `fact_kelulusan` (`tanggal_masuk_key` dan `tanggal_keluar_key`) maupun di `fact_tugas_akhir` (`tanggal_registrasi_key` dan `tanggal_selesai_key`) tanpa membuat tabel duplikat.

Di dbt, Data Mart biasanya dibuat sebagai **View** atau **Materialized View** di BigQuery. *View* memastikan dashboard BI selalu membaca data terbaru tanpa menambah biaya penyimpanan. *Materialized View* dipilih jika kueri agregasi dashboard dijalankan berulang kali dengan pola yang sama.

Berikut contoh kueri SQL Data Mart untuk menghitung KPI Tingkat Kelulusan Tepat Waktu dan KPI Capaian PLO (kode lengkap ada di [dbt_project/models/marts/kelulusan/mart_kelulusan_angkatan.sql](dbt_project/models/marts/kelulusan/mart_kelulusan_angkatan.sql) dan [dbt_project/models/marts/obe/mart_capaian_plo.sql](dbt_project/models/marts/obe/mart_capaian_plo.sql)):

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

Fungsi `SAFE_DIVIDE` mencegah error pembagian nol saat ada angkatan baru yang datanya belum lengkap. Data Mart ini juga sudah mengantisipasi jeda angkatan (*cohort gap*) pada dataset saat ini karena data kelulusan baru mencakup angkatan 2021–2022, sedangkan data PLO berasal dari angkatan 2023–2025. Saat data kelulusan angkatan 2023 sudah tersedia nanti, analisis hubungan nilai PLO dan lama studi bisa langsung dijalankan lewat `mahasiswa_key` tanpa mengubah struktur tabel.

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

Pembangunan Data Warehouse OBE membagi pekerjaan ke tiga komponen utama. Python membaca dan merapikan 12 file Excel sumber, Google BigQuery menyimpan seluruh tabel dalam format per kolom, dan dbt menjalankan transformasi SQL sekaligus pengujian datanya. Rancangan skema tabel dan kueri juga menangani masalah data secara langsung, seperti kolom tertukar, nilai `NULL` pada penyebut KPI, serta perubahan kode kurikulum.

---

## Referensi

1. Kimball, R., & Ross, M. (2013). *The Data Warehouse Toolkit: The Definitive Guide to Dimensional Modeling* (3rd ed.). John Wiley & Sons.
2. Reis, J., & Housley, M. (2022). *Fundamentals of Data Engineering: Plan and Build Robust Data Systems*. O'Reilly Media.
3. Kleppmann, M. (2017). *Designing Data-Intensive Applications: The Big Ideas Behind Reliable, Scalable, and Maintainable Systems*. O'Reilly Media.
4. Google Cloud. (n.d.). BigQuery Documentation: Introduction to Partitioned Tables & Introduction to Clustered Tables. Diakses dari https://cloud.google.com/bigquery/docs/
5. dbt Labs. (n.d.). How We Structure Our dbt Projects. dbt Developer Hub Best Practices. Diakses dari https://docs.getdbt.com/best-practices/
