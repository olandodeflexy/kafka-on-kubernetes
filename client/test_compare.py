import unittest

from compare import compare


class Compare(unittest.TestCase):
    def test_everything_arrived_once(self):
        self.assertEqual(compare([0, 1, 2], [2, 0, 1]), {"confirmed": 3, "lost": 0, "doubled": 0})

    def test_a_confirmed_message_is_gone(self):
        self.assertEqual(compare([0, 1, 2], [0, 2])["lost"], 1)

    def test_a_message_arrived_twice(self):
        self.assertEqual(compare([0, 1], [0, 1, 1])["doubled"], 1)

    def test_an_unconfirmed_message_that_arrived_is_not_a_loss(self):
        # The confirmation got lost on the way, the message didn't.
        self.assertEqual(compare([0], [0, 1]), {"confirmed": 1, "lost": 0, "doubled": 0})


if __name__ == "__main__":
    unittest.main()
