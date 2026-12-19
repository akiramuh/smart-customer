import unittest

from computer_vision.gender_counts import normalize_gender_entry_counts


class GenderEntryCountNormalizationTests(unittest.TestCase):
    def test_complete_counters_are_preserved(self):
        self.assertEqual(
            normalize_gender_entry_counts(
                10, male_entries=4, female_entries=3, unknown_entries=3
            ),
            (4, 3, 3),
        )

    def test_legacy_or_partial_document_is_all_unknown(self):
        self.assertEqual(
            normalize_gender_entry_counts(
                10, male_entries=4, female_entries=None, unknown_entries=2
            ),
            (0, 0, 10),
        )

    def test_missing_total_is_added_to_unknown(self):
        self.assertEqual(
            normalize_gender_entry_counts(
                10, male_entries=4, female_entries=3, unknown_entries=1
            ),
            (4, 3, 3),
        )

    def test_overcount_falls_back_to_unknown(self):
        self.assertEqual(
            normalize_gender_entry_counts(
                10, male_entries=6, female_entries=5, unknown_entries=2
            ),
            (0, 0, 10),
        )

    def test_negative_or_invalid_values_do_not_break_consistency(self):
        self.assertEqual(
            normalize_gender_entry_counts(
                5, male_entries=-2, female_entries="bad", unknown_entries=1
            ),
            (0, 0, 5),
        )


if __name__ == "__main__":
    unittest.main()
