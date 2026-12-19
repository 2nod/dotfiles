"""Temp-DB test for tutor_atsu_sync using real Anki Collection."""

from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

from anki.collection import Collection

CORE_PATH = Path(__file__).resolve().parents[2] / "nix/modules/home/programs/desktop/anki/addon/core.py"

TEST_JOB_ID = "0123456789ab"
TEST_LABEL = "Sample <Me>"
TEST_LABEL_HTML = "Sample &lt;Me&gt;"
EXPECTED_SUBDECKS = {
    "Tutor::ATSU::01 初級編",
    "Tutor::ATSU::02 中上級編",
    "Tutor::ATSU::03 よく使う表現 Part1",
    "Tutor::ATSU::04 よく使う表現 Part2",
    "Tutor::ATSU::05 よく使う表現 Part3",
}


def main() -> None:
    spec = importlib.util.spec_from_file_location("tutor_atsu_core", CORE_PATH)
    assert spec and spec.loader
    core = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = core
    spec.loader.exec_module(core)

    with tempfile.TemporaryDirectory(prefix="tutor-anki-db-") as tmp_str:
        tmp = Path(tmp_str)
        cron = tmp / "cron"
        ja_path = tmp / "ja.json"
        personal_path = tmp / "personal.json"
        source_path = tmp / "source.json"
        out_dir = cron / "output" / TEST_JOB_ID
        out_dir.mkdir(parents=True)
        (cron / "references").mkdir(parents=True)
        (out_dir / "2026-12-19_07-00-00.md").write_text(
            "## Response\n**ターゲット（ATSU #20）:** old\n"
            'ANKI_PAIR: ["ignored old", "無視"]\n\n'
            "## Response\nSECRET_DIARY\n**ターゲット（ATSU #53）:**\n"
            "**ターゲット（ATSU #2）:**\n**ターゲット（ATSU #3）:**\n",
            encoding="utf-8",
        )
        (cron / "references/atsueigo-120-expressions.md").write_text(
            "1. **on the same page** — Stay on the same page. (PDF p.5)\n"
            "2. **call it a day** — Let's call it a day. (PDF p.6)\n"
            "3. **hang in there** — Hang in there! (PDF p.7)\n"
            "53. **take a rain check** — Mind if I take a rain check? (PDF p.37)\n",
            encoding="utf-8",
        )

        col = Collection(str(tmp / "collection.anki2"))
        try:
            # 0. Missing or invalid source.json -> strict no-op (no subdecks, no notes)
            r0 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r0.added_numbers == () and r0.updated_numbers == ()
            assert not ({d["name"] for d in col.decks.all()} & EXPECTED_SUBDECKS)

            for bad_payload in (
                {"job_id": "ABCDEF012345", "label": TEST_LABEL},
                {"job_id": "0123456789a", "label": TEST_LABEL},
                {"job_id": "0123456789ab\n", "label": TEST_LABEL},
                {"job_id": "../012345678", "label": TEST_LABEL},
                {"job_id": TEST_JOB_ID, "label": ""},
            ):
                source_path.write_text(json.dumps(bad_payload), encoding="utf-8")
                rb = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
                assert rb.added_numbers == () and rb.updated_numbers == ()
                assert col.find_notes("tag:tutor::atsu::053") == []

            # 1. Valid source.json -> creates 5 subdecks; new notes go straight to section subdecks
            source_path.write_text(
                json.dumps({"job_id": TEST_JOB_ID, "label": TEST_LABEL}),
                encoding="utf-8",
            )
            r1 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r1.added_numbers == (53, 2, 3) and r1.updated_numbers == ()
            assert EXPECTED_SUBDECKS.issubset({d["name"] for d in col.decks.all()})

            n53 = col.get_note(col.find_notes("tag:tutor::atsu::053")[0])
            assert col.decks.name(n53.cards()[0].did) == "Tutor::ATSU::02 中上級編"
            assert set(n53.tags) == {"tutor::atsu::053", "Tutor::教材::中上級編"}

            # 2. Simulate pre-migration ja-translated auto card in parent Tutor::ATSU,
            #    hand-edited #2, and #3 moved to Other deck
            ja_data = {
                "1": ["同じ認識", "認識を合わせよう"],
                "2": ["切り上げる", "今日は切り上げよう"],
                "3": ["踏ん張る", "頑張って"],
                "53": ["また今度 <意味>", "今夜はまた今度 & 確認"],
            }
            ja_path.write_text(json.dumps(ja_data), encoding="utf-8")
            n53.fields[1] = (
                "<b>また今度 &lt;意味&gt;</b><br><br>Mind if I take a rain check?<br>今夜はまた今度 &amp; 確認"
            )
            n53.tags = ["tutor::atsu::053"]
            col.update_note(n53)
            col.set_deck([n53.cards()[0].id], col.decks.id("Tutor::ATSU"))

            n2 = col.get_note(col.find_notes("tag:tutor::atsu::002")[0])
            n2.fields[1] = "custom edit"
            n2.tags = ["tutor::atsu::002"]
            col.update_note(n2)

            n3 = col.get_note(col.find_notes("tag:tutor::atsu::003")[0])
            n3.tags = ["tutor::atsu::003"]
            col.update_note(n3)
            col.set_deck([n3.cards()[0].id], col.decks.id("Other"))

            # 3. personal.json (newest first, dedup + max 3) upgrades legacy ja-translated #53
            #    with HTML-escaped label and moves it to Tutor::ATSU::02 中上級編
            personal_path.write_text(
                json.dumps(
                    {
                        "53": [
                            ["P1 <en>", "訳1 & a"],
                            ["P2", "訳2"],
                            ["p1 <en>", "重複は無視"],
                            ["P3", "訳3"],
                            ["P4", "4件目は入らない"],
                        ],
                        "1": [["Personal #1", "個人訳1"]],
                    }
                ),
                encoding="utf-8",
            )
            r2 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r2.added_numbers == () and r2.updated_numbers == (53,)
            n53 = col.get_note(n53.id)
            assert col.decks.name(n53.cards()[0].did) == "Tutor::ATSU::02 中上級編"
            assert set(n53.tags) == {"tutor::atsu::053", "Tutor::教材::中上級編"}
            expected_body = (
                "<b>また今度 &lt;意味&gt;</b><br><br>Mind if I take a rain check?<br>今夜はまた今度 &amp; 確認"
                f"<br><br><b>{TEST_LABEL_HTML}</b><br>"
                "P1 &lt;en&gt;<br>訳1 &amp; a<br><br>P2<br>訳2<br><br>P3<br>訳3"
            )
            expected_digest = hashlib.sha256(
                f"take a rain check\n\0\n{expected_body}".encode("utf-8")
            ).hexdigest()
            assert n53.fields[1] == f"{expected_body}<!-- tutor-atsu-sha256:{expected_digest} -->"
            assert "P4" not in n53.fields[1] and "SECRET_DIARY" not in n53.fields[1]
            assert col.get_note(n2.id).fields[1] == "custom edit"
            assert col.get_note(n2.id).tags == ["tutor::atsu::002"]
            assert col.decks.name(col.get_note(n3.id).cards()[0].did) == "Other"
            assert col.get_note(n3.id).tags == ["tutor::atsu::003"]

            # 4. Re-run with same label keeps body/checksum intact (idempotent no-op)
            r3 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r3.added_numbers == () and r3.updated_numbers == ()

            # 5. Cron ANKI_PAIR takes priority over personal.json; prose body is ignored
            (out_dir / "2026-12-20_07-00-00.md").write_text(
                "## Response\nDO_NOT_LEAK_PROSE\n"
                "**ターゲット（ATSU #53）:**\n"
                'ANKI_PAIR: ["Cron <new>", "クロン訳 & 1"]\n'
                "**ターゲット（ATSU #1）:**\n"
                'ANKI_PAIR: ["Cron #1", "クロン訳#1"]\n',
                encoding="utf-8",
            )
            r4 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r4.added_numbers == (1,) and r4.updated_numbers == (53,)
            n53 = col.get_note(n53.id)
            assert (
                f"<br><br><b>{TEST_LABEL_HTML}</b><br>"
                "Cron &lt;new&gt;<br>クロン訳 &amp; 1<br><br>P1 &lt;en&gt;<br>訳1 &amp; a<br><br>P2<br>訳2"
            ) in n53.fields[1]
            assert "P3" not in n53.fields[1] and "DO_NOT_LEAK_PROSE" not in n53.fields[1]

            n1 = col.get_note(col.find_notes("tag:tutor::atsu::001")[0])
            assert col.decks.name(n1.cards()[0].did) == "Tutor::ATSU::01 初級編"
            assert (
                f"<br><br><b>{TEST_LABEL_HTML}</b><br>Cron #1<br>クロン訳#1<br><br>Personal #1<br>個人訳1"
            ) in n1.fields[1]

            # 6. Disappearing ja.json / personal.json / ANKI_PAIR must NOT erase existing examples
            saved_n53_back = n53.fields[1]
            ja_path.unlink()
            personal_path.unlink()
            (out_dir / "2026-12-20_07-00-00.md").unlink()
            r5 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r5.added_numbers == () and r5.updated_numbers == ()
            assert col.get_note(n53.id).fields[1] == saved_n53_back

            # 7. Hand-editing a checksum-stamped card protects it from future auto-updates
            n53.fields[1] = n53.fields[1].replace("Cron &lt;new&gt;", "My hand edit")
            col.update_note(n53)
            personal_path.write_text(json.dumps({"53": [["Brand new", "新しい"]]}), encoding="utf-8")
            r6 = core.sync_tutor_atsu(col, cron_dir=cron, translations_path=ja_path)
            assert r6.updated_numbers == ()
            assert "My hand edit" in col.get_note(n53.id).fields[1]
        finally:
            col.close()
    print("PASS: tutor-anki-addon temp-DB test succeeded")


if __name__ == "__main__":
    main()
