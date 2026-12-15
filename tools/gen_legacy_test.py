"""Focused tests for Legacy rewards and objective metadata."""

import contextlib
import io
import unittest
from collections import defaultdict

from db2 import CRITERIA_KINDS
from gen_legacy import Achievements, reward_achievements


def tables(rows, achievements):
    return {
        "TraitCurrencySource": {i: row for i, row in enumerate(rows)},
        "Achievement": {achievement: {} for achievement in achievements},
    }


class RewardAchievementTests(unittest.TestCase):
    def test_keeps_rows_the_build_defines(self):
        data = tables(
            [
                {"TraitCurrencyID": 4225, "AchievementID": 11},
                {"TraitCurrencyID": 4225, "AchievementID": 12},
                {"TraitCurrencyID": 3820, "AchievementID": 13},
            ],
            [11, 12],
        )
        self.assertEqual(reward_achievements(data), {11, 12})

    def test_drops_a_row_whose_achievement_was_deleted(self):
        data = tables(
            [
                {"TraitCurrencyID": 4225, "AchievementID": 11},
                {"TraitCurrencyID": 4225, "AchievementID": 64283},
            ],
            [11],
        )
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            self.assertEqual(reward_achievements(data), {11})
        self.assertIn("64283", stderr.getvalue())

    def test_empty_reward_set_is_an_error(self):
        data = tables([{"TraitCurrencyID": 4225, "AchievementID": 64283}], [])
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(ValueError):
            reward_achievements(data)

    def test_zero_reward_is_an_error(self):
        data = tables([{"TraitCurrencyID": 4225, "AchievementID": 0}], [0])
        with self.assertRaises(ValueError):
            reward_achievements(data)


class QuestAlternativeTests(unittest.TestCase):
    def test_unnamed_quest_alternatives_share_the_achievement_description(self):
        root = {"Parent": 0, "CriteriaID": 0, "Operator": 8, "Amount": 1, "Description_lang": "Internal label"}
        leaf = {"Parent": 1, "Operator": 0, "Amount": 1, "Description_lang": ""}
        data = {
            "Achievement": {
                10: {
                    "Criteria_tree": 1,
                    "Shares_criteria": 0,
                    "Description_lang": "Complete the questline.",
                    "Title_lang": "The Questline",
                },
            },
            "Criteria": {4: {"Type": 27, "Asset": 40}, 5: {"Type": 27, "Asset": 50}},
            "CriteriaTree": {1: root, 2: dict(leaf, ID=2, CriteriaID=4), 3: dict(leaf, ID=3, CriteriaID=5)},
        }
        graph = Achievements(data)
        self.assertEqual(graph.objective_details(10, 4), ("Complete the questline.", 1))
        self.assertEqual(graph.objective_details(10, 5), ("Complete the questline.", 1))
        root["Amount"] = 2
        with self.assertRaisesRegex(ValueError, "empty objective name"):
            graph.objective_details(10, 4)


class ReputationCriteriaTests(unittest.TestCase):
    def test_type_46_leaves_expand_as_reputation(self):
        # Master of Alterac Valley: one-of tree over the two faction reputations, which the client repointed
        # from type-243 criteria to the classic type-46 ones (same Asset = faction ID).
        root = {
            "ID": 221565,
            "Parent": 0,
            "CriteriaID": 0,
            "Operator": 8,
            "Amount": 1,
            "Description_lang": "Master of Alterac Valley",
        }
        leaf = {"Parent": 221565, "Operator": 0, "Amount": 1, "Description_lang": "Exalted with the faction"}
        data = {
            "Achievement": {
                62046: {
                    "Criteria_tree": 221565,
                    "Shares_criteria": 0,
                    "Description_lang": "Reach exalted reputation with the Frostwolf Clan or Stormpike Guard.",
                    "Title_lang": "Master of Alterac Valley",
                },
            },
            "Criteria": {5320: {"Type": 46, "Asset": 729}, 5335: {"Type": 46, "Asset": 730}},
            "CriteriaTree": {221565: root, 1: dict(leaf, ID=1, CriteriaID=5320), 2: dict(leaf, ID=2, CriteriaID=5335)},
        }
        graph = Achievements(data)
        graph.expand(62046, 62046, defaultdict(set), set())
        kinds = {cid: CRITERIA_KINDS[data["Criteria"][cid]["Type"]] for cid in graph.leaves(62046)}
        self.assertEqual(kinds, {5320: "reputation", 5335: "reputation"})


if __name__ == "__main__":
    unittest.main()
