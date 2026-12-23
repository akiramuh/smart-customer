import unittest

from computer_vision.visitor_gender import (
    FEMALE, MALE, UNKNOWN, TrackGenderAggregator, normalize_gender_label,
)


class TrackGenderAggregatorTests(unittest.TestCase):
    def test_class_name_aliases_are_normalized(self):
        self.assertEqual(normalize_gender_label("laki-laki"), MALE)
        self.assertEqual(normalize_gender_label("Perempuan"), FEMALE)
        self.assertIsNone(normalize_gender_label("hijab"))

    def test_repeated_confident_observations_produce_male_estimate(self):
        aggregator = TrackGenderAggregator(min_observations=3, min_confidence=0.7)
        for _ in range(3):
            aggregator.add_observation(1, {"male": 0.91, "female": 0.09}, now=1)
        self.assertEqual(aggregator.estimate(1, now=1), MALE)

    def test_repeated_confident_observations_produce_female_estimate(self):
        aggregator = TrackGenderAggregator(min_observations=2, min_confidence=0.7)
        for _ in range(2):
            aggregator.add_observation(2, {"male": 0.08, "female": 0.92}, now=1)
        self.assertEqual(aggregator.estimate(2, now=1), FEMALE)

    def test_insufficient_observations_are_unknown(self):
        aggregator = TrackGenderAggregator(min_observations=3)
        aggregator.add_observation(1, {"male": 0.98, "female": 0.02}, now=1)
        self.assertEqual(aggregator.estimate(1, now=1), UNKNOWN)

    def test_uncertain_scores_are_unknown(self):
        aggregator = TrackGenderAggregator(min_observations=2, min_confidence=0.7)
        aggregator.add_observation(1, {"male": 0.55, "female": 0.45}, now=1)
        aggregator.add_observation(1, {"male": 0.52, "female": 0.48}, now=1)
        self.assertEqual(aggregator.estimate(1, now=1), UNKNOWN)

    def test_estimate_details_expose_smoothed_scores_and_observation_count(self):
        aggregator = TrackGenderAggregator(min_observations=2, min_confidence=0.7)
        aggregator.add_observation(9, {"male": 0.90, "female": 0.10}, now=1)
        aggregator.add_observation(9, {"male": 0.80, "female": 0.20}, now=1)
        label, male_score, female_score, observations = aggregator.estimate_details(9, now=1)
        self.assertEqual(label, MALE)
        self.assertAlmostEqual(male_score, 0.85)
        self.assertAlmostEqual(female_score, 0.15)
        self.assertEqual(observations, 2)

    def test_non_finite_probabilities_are_rejected(self):
        aggregator = TrackGenderAggregator(min_observations=1)
        with self.assertRaisesRegex(ValueError, "finite values"):
            aggregator.add_observation(1, {"male": float("nan"), "female": 0.1}, now=1)

    def test_expired_track_is_unknown(self):
        aggregator = TrackGenderAggregator(min_observations=1, track_timeout_seconds=2)
        aggregator.add_observation(4, {"male": 0.95, "female": 0.05}, now=1)
        self.assertEqual(aggregator.estimate(4, now=4), UNKNOWN)

    def test_clear_forgets_track_estimates(self):
        aggregator = TrackGenderAggregator(min_observations=1)
        aggregator.add_observation(3, {"male": 0.95, "female": 0.05}, now=1)
        aggregator.clear()
        self.assertEqual(aggregator.estimate(3, now=1), UNKNOWN)

    def test_observe_many_batches_multiple_people_in_one_model_call(self):
        from computer_vision.visitor_gender import VisitorGenderClassifier

        class FakeCrop:
            size = 100

        class FakeFrame:
            shape = (120, 120, 3)

            def __getitem__(self, _):
                return FakeCrop()

        class FakeProbabilities:
            def __init__(self, values):
                self.data = values

        class FakeResult:
            def __init__(self, values):
                self.probs = FakeProbabilities(values)

        class FakeModel:
            def __init__(self):
                self.calls = []

            def predict(self, **kwargs):
                self.calls.append(kwargs)
                return [
                    FakeResult([0.96, 0.04]),
                    FakeResult([0.03, 0.97]),
                ]

        classifier = VisitorGenderClassifier.__new__(VisitorGenderClassifier)
        classifier.model = FakeModel()
        classifier.class_categories = {0: MALE, 1: FEMALE}
        classifier.class_count = 2
        classifier.aggregator = TrackGenderAggregator(min_observations=1)
        classifier.sample_interval_frames = 1
        classifier.image_size = 224
        classifier.device = None
        classifier._last_sample_frame = {}
        classifier._last_seen = {}
        classifier.track_timeout_seconds = 15.0

        classifier.observe_many(
            FakeFrame(),
            [(11, (0, 0, 60, 90)), (12, (20, 10, 90, 110))],
            frame_index=1,
        )

        self.assertEqual(len(classifier.model.calls), 1)
        self.assertEqual(len(classifier.model.calls[0]["source"]), 2)
        self.assertEqual(classifier.model.calls[0]["imgsz"], 224)
        self.assertEqual(classifier.estimate(11), MALE)
        self.assertEqual(classifier.estimate(12), FEMALE)
        self.assertEqual(classifier.estimate_details(11)[3], 1)

    def test_batch_result_count_mismatch_raises_clear_error(self):
        from computer_vision.visitor_gender import VisitorGenderClassifier

        class FakeCrop:
            size = 100

        class FakeFrame:
            shape = (120, 120, 3)

            def __getitem__(self, _):
                return FakeCrop()

        class FakeModel:
            def predict(self, **kwargs):
                return []

        classifier = VisitorGenderClassifier.__new__(VisitorGenderClassifier)
        classifier.model = FakeModel()
        classifier.class_categories = {0: MALE, 1: FEMALE}
        classifier.class_count = 2
        classifier.aggregator = TrackGenderAggregator(min_observations=1)
        classifier.sample_interval_frames = 1
        classifier.image_size = 224
        classifier.device = None
        classifier._last_sample_frame = {}
        classifier._last_seen = {}
        classifier.track_timeout_seconds = 15.0

        with self.assertRaisesRegex(RuntimeError, "different number of results"):
            classifier.observe_many(
                FakeFrame(), [(11, (0, 0, 60, 90))], frame_index=1
            )


if __name__ == "__main__":
    unittest.main()
