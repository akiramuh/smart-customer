import unittest

from computer_vision.camera_stream import is_network_camera_source, open_capture


class FakeCapture:
    def __init__(self, opened=True):
        self.opened = opened
        self.released = False
        self.settings = []

    def isOpened(self):
        return self.opened

    def release(self):
        self.released = True

    def set(self, prop, value):
        self.settings.append((prop, value))
        return True


class FakeCV2:
    CAP_FFMPEG = 1900
    CAP_DSHOW = 700
    CAP_PROP_OPEN_TIMEOUT_MSEC = 53
    CAP_PROP_READ_TIMEOUT_MSEC = 54
    CAP_PROP_BUFFERSIZE = 38

    def __init__(self, captures=None):
        self.captures = list(captures or [FakeCapture()])
        self.calls = []

    def VideoCapture(self, *args):
        self.calls.append(args)
        if self.captures:
            return self.captures.pop(0)
        return FakeCapture(opened=False)


class CameraStreamTests(unittest.TestCase):
    def test_detects_supported_network_schemes(self):
        for url in (
            "rtsp://camera/stream",
            "rtsps://camera/stream",
            "http://camera/live",
            "https://camera/live",
        ):
            self.assertTrue(is_network_camera_source(url))
        self.assertFalse(is_network_camera_source("recordings/shop.mp4"))
        self.assertFalse(is_network_camera_source(0))

    def test_rtsp_uses_ffmpeg_with_open_and_read_timeouts(self):
        cv2 = FakeCV2()
        open_capture(
            cv2,
            "rtsp://camera/stream",
            open_timeout_ms=4000,
            read_timeout_ms=6000,
            platform_name="nt",
        )
        self.assertEqual(
            cv2.calls[0],
            (
                "rtsp://camera/stream",
                cv2.CAP_FFMPEG,
                [
                    cv2.CAP_PROP_OPEN_TIMEOUT_MSEC, 4000,
                    cv2.CAP_PROP_READ_TIMEOUT_MSEC, 6000,
                ],
            ),
        )

    def test_http_stream_also_uses_timeout_parameters(self):
        cv2 = FakeCV2()
        open_capture(cv2, "http://camera/live")
        self.assertEqual(cv2.calls[0][1], cv2.CAP_FFMPEG)
        self.assertEqual(cv2.calls[0][2][1], 5000)
        self.assertEqual(cv2.calls[0][2][3], 5000)

    def test_network_source_fails_closed_without_timeout_support(self):
        class FakeCV2WithoutReadTimeout(FakeCV2):
            def __getattribute__(self, name):
                if name == "CAP_PROP_READ_TIMEOUT_MSEC":
                    raise AttributeError(name)
                return super().__getattribute__(name)

        cv2 = FakeCV2WithoutReadTimeout()
        with self.assertRaisesRegex(RuntimeError, "bounded network-camera timeouts"):
            open_capture(cv2, "rtsp://camera/stream")
        self.assertEqual(cv2.calls, [])

    def test_network_open_failure_is_reported_without_unbounded_fallback(self):
        cv2 = FakeCV2()
        def fail(*_args):
            raise OSError("backend error")
        cv2.VideoCapture = fail
        with self.assertRaisesRegex(RuntimeError, "FFmpeg timeouts enabled"):
            open_capture(cv2, "rtsp://camera/stream")

    def test_windows_usb_uses_directshow_then_falls_back(self):
        first = FakeCapture(opened=False)
        second = FakeCapture(opened=True)
        cv2 = FakeCV2([first, second])
        capture = open_capture(cv2, 0, platform_name="nt")
        self.assertIs(capture, second)
        self.assertTrue(first.released)
        self.assertEqual(cv2.calls, [(0, cv2.CAP_DSHOW), (0,)])

    def test_video_file_uses_default_backend(self):
        cv2 = FakeCV2()
        open_capture(cv2, "recordings/shop.mp4")
        self.assertEqual(cv2.calls, [("recordings/shop.mp4",)])

    def test_non_positive_timeouts_are_rejected(self):
        with self.assertRaises(ValueError):
            open_capture(FakeCV2(), "rtsp://camera/stream", read_timeout_ms=0)


if __name__ == "__main__":
    unittest.main()
