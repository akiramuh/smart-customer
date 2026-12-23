import unittest

from computer_vision.occupancy import estimate_current_occupancy


class OccupancyTests(unittest.TestCase):
    def test_equal_entries_and_exits_means_empty_store(self):
        self.assertEqual(estimate_current_occupancy(3, 3), 0)

    def test_more_entries_than_exits_returns_people_inside(self):
        self.assertEqual(estimate_current_occupancy(5, 3), 2)

    def test_more_exits_than_entries_never_returns_negative_occupancy(self):
        self.assertEqual(estimate_current_occupancy(2, 4), 0)

    def test_zero_movements_means_zero_occupancy(self):
        self.assertEqual(estimate_current_occupancy(0, 0), 0)


if __name__ == "__main__":
    unittest.main()
