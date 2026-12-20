-- 000027_quran_divisions.up.sql
-- F-007 / ADR-029: immutable reference of the Medina Mushaf divisions, with one
-- row per Surah segment of each of the 240 Rub'.

-- Fail fast instead of queueing other queries behind a long transaction.
-- After a timeout: migrate force 26, then retry.
SET LOCAL lock_timeout = '5s';

CREATE TABLE quran_divisions (
    id SERIAL PRIMARY KEY,
    surah_id INTEGER NOT NULL,
    from_ayah INTEGER NOT NULL,
    to_ayah INTEGER NOT NULL,
    juz_number INTEGER NOT NULL,
    hizb_number INTEGER NOT NULL,
    rub_number INTEGER NOT NULL,
    CONSTRAINT fk_quran_divisions_surah_id FOREIGN KEY (surah_id) REFERENCES quran_surahs(id),
    CONSTRAINT ck_quran_divisions_from_ayah CHECK (from_ayah >= 1),
    CONSTRAINT ck_quran_divisions_to_ayah CHECK (to_ayah >= from_ayah),
    CONSTRAINT ck_quran_divisions_juz_number CHECK (juz_number BETWEEN 1 AND 30),
    CONSTRAINT ck_quran_divisions_hizb_number CHECK (hizb_number BETWEEN 1 AND 60),
    CONSTRAINT ck_quran_divisions_rub_number CHECK (rub_number BETWEEN 1 AND 240),
    CONSTRAINT uq_quran_divisions_surah_from UNIQUE (surah_id, from_ayah)
);

-- The table stays empty here. The verified boundaries arrive in a later migration
-- of their own, so that a database already past 27 receives them too. Until then,
-- "make release-check" fails.
