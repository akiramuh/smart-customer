import unittest

from computer_vision.line_counter import VirtualLineCounter


class VirtualLineCounterTests(unittest.TestCase):
    def setUp(self):
        self.frame_size = (1000, 800)

    def test_horizontal_line_counts_confirmed_negative_to_positive(self):
        counter = VirtualLineCounter(
            (0.1, 0.5), (0.9, 0.5), deadband_px=5, confirm_frames=2
        )
        self.assertIsNone(counter.update(7, (500, 300), frame_size=self.frame_size, now=0))
        self.assertIsNone(counter.update(7, (500, 410), frame_size=self.frame_size, now=1))
        self.assertEqual(
            counter.update(7, (500, 430), frame_size=self.frame_size, now=2),
            "negative-to-positive",
        )
        self.assertIsNone(counter.update(7, (500, 450), frame_size=self.frame_size, now=3))

    def test_diagonal_line_detects_crossing_using_signed_distance(self):
        counter = VirtualLineCounter(
            (0.1, 0.8), (0.9, 0.2), deadband_px=5, confirm_frames=2
        )
        self.assertIsNone(counter.update(3, (500, 600), frame_size=self.frame_size, now=0))
        self.assertIsNone(counter.update(3, (500, 300), frame_size=self.frame_size, now=1))
        self.assertEqual(
            counter.update(3, (500, 270), frame_size=self.frame_size, now=2),
            "positive-to-negative",
        )

    def test_reverse_crossing_is_detected_after_entry(self):
        counter = VirtualLineCounter(
            (0.1, 0.5), (0.9, 0.5), deadband_px=5, confirm_frames=2
        )
        counter.update(1, (500, 300), frame_size=self.frame_size, now=0)
        counter.update(1, (500, 420), frame_size=self.frame_size, now=1)
        self.assertEqual(
            counter.update(1, (500, 450), frame_size=self.frame_size, now=2),
            "negative-to-positive",
        )
        counter.update(1, (500, 300), frame_size=self.frame_size, now=3)
        self.assertEqual(
            counter.update(1, (500, 280), frame_size=self.frame_size, now=4),
            "positive-to-negative",
        )

    def test_deadband_avoids_jitter_crossings(self):
        counter = VirtualLineCounter(
            (0.1, 0.5), (0.9, 0.5), deadband_px=8, confirm_frames=2
        )
        counter.update(1, (500, 600), frame_size=self.frame_size, now=0)
        self.assertIsNone(counter.update(1, (500, 400), frame_size=self.frame_size, now=1))
        self.assertIsNone(counter.update(1, (500, 405), frame_size=self.frame_size, now=2))
        self.assertIsNone(counter.update(1, (500, 395), frame_size=self.frame_size, now=3))
        self.assertIsNone(counter.update(1, (500, 600), frame_size=self.frame_size, now=4))

    def test_new_track_inside_deadband_does_not_create_event(self):
        counter = VirtualLineCounter(
            (0.1, 0.5), (0.9, 0.5), deadband_px=8, confirm_frames=1
        )
        self.assertIsNone(counter.update(1, (500, 400), frame_size=self.frame_size, now=0))
        self.assertIsNone(counter.update(1, (500, 600), frame_size=self.frame_size, now=1))

    def test_crossing_extension_outside_door_segment_is_ignored(self):
        counter = VirtualLineCounter(
            (0.2, 0.5), (0.8, 0.5), deadband_px=5, confirm_frames=1
        )
        counter.update(9, (100, 300), frame_size=self.frame_size, now=0)
        self.assertIsNone(
            counter.update(9, (100, 500), frame_size=self.frame_size, now=1)
        )

    def test_expired_track_id_is_reinitialized(self):
        counter = VirtualLineCounter(
            (0.1, 0.5), (0.9, 0.5), deadband_px=5, confirm_frames=1,
            track_timeout_seconds=2,
        )
        counter.update(5, (500, 600), frame_size=self.frame_size, now=0)
        self.assertEqual(
            counter.update(5, (500, 380), frame_size=self.frame_size, now=1),
            "positive-to-negative",
        )
        self.assertIsNone(
            counter.update(5, (500, 600), frame_size=self.frame_size, now=5)
        )

    def test_line_endpoints_are_validated(self):
        with self.assertRaises(ValueError):
            VirtualLineCounter((0.1, 0.5), (0.1, 0.5))


if __name__ == "__main__":
    unittest.main()
