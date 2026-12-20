package progress

const listDivisionSegmentsQuery = `
SELECT d.surah_id, s.name_arabic, s.name_transliterated, d.from_ayah, d.to_ayah, d.juz_number, d.hizb_number, d.rub_number
FROM quran_divisions d
JOIN quran_surahs s ON s.id = d.surah_id
ORDER BY d.surah_id, d.from_ayah`
