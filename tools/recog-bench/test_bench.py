import unittest

from bench import Attempt, EngineReport, choose, load_samples, score
from normalize import clean_latex, equivalent, normalize


class NormalizeTests(unittest.TestCase):
    def test_four_rules_from_the_report(self):
        self.assertTrue(equivalent("f(x) = x^3 - 3x", "f(x)=x^3-3x"))
        self.assertTrue(equivalent("3x^2\\cdot 2", "3x^2\\times2"))
        self.assertTrue(equivalent("3x^2\\cdot 2", "3x^2 2"))
        self.assertTrue(equivalent("3x^{2}-3", "3x^2-3"))
        self.assertTrue(equivalent("x^3−3x", "x^3-3x"))
        self.assertTrue(equivalent("x^3－3x", "x^3-3x"))
        self.assertTrue(equivalent("\\int x^2\\,dx", "\\int x^2 dx"))
        self.assertFalse(equivalent("x^{12}", "x^12"))
        self.assertFalse(equivalent("3x^2-3x", "3x^2-3"))

    def test_normalize_output(self):
        self.assertEqual(normalize("f'(x) = 3x^{2} − 3"), "f'(x)=3x^2-3")

    def test_clean_latex(self):
        self.assertEqual(clean_latex("```latex\nf(x)=x^3-3x\n```"), "f(x)=x^3-3x")
        self.assertEqual(clean_latex("$f(x)=x^3$"), "f(x)=x^3")
        self.assertEqual(clean_latex("\\[ f'(x)=3x^2-3 \\]"), "f'(x)=3x^2-3")
        self.assertEqual(clean_latex("LaTeX: x^2。"), "x^2")
        self.assertEqual(clean_latex("   "), "")


class ScoringTests(unittest.TestCase):
    def setUp(self):
        self.samples = load_samples()

    def perfect(self, name, ms):
        report = EngineReport(name)
        for s in self.samples:
            reps = 3 if s.golden else 1
            for rep in range(1, reps + 1):
                report.add(Attempt(s.id, rep, s.latex, ms))
        return report

    def test_samples_file_has_twenty_rows_and_six_golden(self):
        self.assertEqual(len(self.samples), 20)
        self.assertEqual([s.id for s in self.samples if s.golden], ["S01", "S02", "S03", "S04", "S05", "S06"])

    def test_perfect_engine_passes(self):
        s = score(self.perfect("Flash", 800), self.samples, 2000, use_p90=True)
        self.assertTrue(s.passes)
        self.assertEqual(s.correct_samples, 20)

    def test_one_golden_miss_fails_even_with_high_accuracy(self):
        report = self.perfect("Flash", 800)
        report.attempts["S03"][1] = Attempt("S03", 2, "f'(x)=3x^2-3", 800)
        s = score(report, self.samples, 2000, use_p90=True)
        self.assertFalse(s.golden_ok)
        self.assertFalse(s.passes)

    def test_slow_engine_fails(self):
        s = score(self.perfect("Flash", 2500), self.samples, 2000, use_p90=True)
        self.assertFalse(s.passes)

    def test_selection_rule(self):
        good = score(self.perfect("MyScript", 300), self.samples, 500, use_p90=True)
        slow = score(self.perfect("Flash", 2500), self.samples, 2000, use_p90=True)
        self.assertEqual(choose(good, slow), "MyScript")
        self.assertEqual(choose(slow, good), "Flash")
        self.assertEqual(choose(slow, slow), "回放")
        self.assertEqual(choose(None, None), "回放")


if __name__ == "__main__":
    unittest.main()
