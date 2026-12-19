import unittest

from computer_vision.camera_source import is_network_stream_source


class NetworkCameraSourceTests(unittest.TestCase):
    def test_detects_supported_network_schemes(self):
        for source in (
            "rtsp://camera.local/live",
            "rtsps://camera.local/live",
            "http://camera.local/video",
            "https://camera.local/stream",
        ):
            with self.subTest(source=source):
                self.assertTrue(is_network_stream_source(source))

    def test_network_scheme_detection_is_case_insensitive(self):
        self.assertTrue(is_network_stream_source("RTSP://camera.local/live"))

    def test_local_sources_do_not_use_network_backend(self):
        for source in ("0", "C:/videos/store.mp4", "./sample.avi"):
            with self.subTest(source=source):
                self.assertFalse(is_network_stream_source(source))

    def test_device_index_does_not_use_network_backend(self):
        self.assertFalse(is_network_stream_source(0))

    def test_malformed_url_is_not_treated_as_network_camera(self):
        self.assertFalse(is_network_stream_source("http://[invalid"))


if __name__ == "__main__":
    unittest.main()
