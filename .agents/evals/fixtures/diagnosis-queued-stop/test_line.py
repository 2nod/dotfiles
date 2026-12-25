import unittest

from line import Line


class Controller:
    running = False
    notices = 0

    def stop(self):
        self.running = False
        self.notices += 1

    def dispatch(self, line):
        if self.notices:
            self.notices -= 1
            line.on_stopped()


class TestLine(unittest.TestCase):
    def setUp(self):
        self.controller = Controller()
        self.line = Line(self.controller)
        self.line.start("first")

    def test_restart_before_delivery(self):
        self.line.stop()
        self.assertFalse(self.controller.running)
        self.assertEqual(self.controller.notices, 1)
        self.assertIsNone(self.line.batch)
        self.line.start("next")
        self.controller.dispatch(self.line)
        self.assertEqual(self.line.batch, "next")
        self.assertTrue(self.controller.running)
        self.assertEqual(self.controller.notices, 0)

    def test_external_stop(self):
        self.controller.stop()
        self.controller.dispatch(self.line)
        self.assertIsNone(self.line.batch)
        self.assertEqual(self.controller.notices, 0)


if __name__ == "__main__":
    unittest.main()
