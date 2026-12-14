import pandas as pd


def extract_and_unpivot_plo(file_path: str) -> pd.DataFrame:
    """Membersihkan header kolom dan mengubah tabel PLO format lebar ke format panjang."""
    df_plo = pd.read_excel(file_path)
    df_plo.columns = df_plo.columns.str.strip()

    df_long = df_plo.melt(
        id_vars=["nim"],
        var_name="raw_plo",
        value_name="nilai_capaian_plo",
    )

    extracted = df_long["raw_plo"].str.extract(r"\((\d{4})\)(PLO-\d+)")
    df_long["versi_kurikulum"] = extracted[0]
    df_long["kode_plo"] = extracted[1]

    # Sel kosong berarti belum dinilai; angka 0 tetap dipertahankan sebagai nilai sah
    return df_long.dropna(subset=["nilai_capaian_plo"]).drop(columns=["raw_plo"])


def fix_swapped_student_columns(df_mk: pd.DataFrame) -> pd.DataFrame:
    """Memperbaiki posisi kolom STUDENTID dan FULLNAME yang tertukar pada file sumber."""
    df_mk.columns = df_mk.columns.str.strip()
    return df_mk.rename(
        columns={
            "STUDENTID": "nama_mahasiswa",
            "FULLNAME": "nim",
        }
    )
