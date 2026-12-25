import unittest
from workshop import submit


class Loom:
    def __init__(self, requested, failure):
        self.requested = requested
        self.failure = failure
        self.active = 'red'
        self.actions = []

    def cancel(self):
        self.actions.append('cancel')
        self.requested = self.active

    def check_idle(self):
        self.actions.append('check')
        if self.requested != self.active:
            raise RuntimeError('selection outstanding')

    def start(self, pattern):
        self.actions.append((pattern, self.active))


class Retry(unittest.TestCase):
    def test_rejected(self):
        loom = Loom('blue', 'blue')
        submit(loom, 'lace')
        self.assertEqual(loom.actions, ['cancel', 'check', ('lace', 'red')])

    def test_undecided_or_unrelated(self):
        for failure in (None, 'blue-2'):
            loom = Loom('blue', failure)
            with self.assertRaises(RuntimeError):
                submit(loom, 'stripe')
            self.assertEqual(loom.actions, ['check'])
            self.assertEqual(loom.requested, 'blue')

    def test_idle(self):
        loom = Loom('red', 'red')
        submit(loom, 'dot')
        self.assertEqual(loom.actions, ['check', ('dot', 'red')])


if __name__ == '__main__':
    unittest.main()
