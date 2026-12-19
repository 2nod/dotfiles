from __future__ import annotations

from dataclasses import dataclass
import hashlib
import html
import json
from pathlib import Path
import re
from typing import Any

DECK_NAME = "Tutor::ATSU"
TAG_PREFIX = "tutor::atsu::"
ENABLE_FILENAME = "tutor-atsu-sync.enabled"
DEFAULT_CRON_DIR_REL = Path(".hermes/profiles/english-tutor/cron")
DEFAULT_DATA_DIR_REL = Path(".local/share/anki-tutor")
DEFAULT_TRANSLATIONS_REL = DEFAULT_DATA_DIR_REL / "ja.json"
DEFAULT_LABEL = "自分なら"
OUTPUT_DIR_REL = Path("output")
REFERENCES_REL = Path("references/atsueigo-120-expressions.md")
MIN_ATSU_NUM = 1
MAX_ATSU_NUM = 120
MAX_PERSONAL_PAIRS = 3

SECTIONS: tuple[tuple[int, int, str, str], ...] = (
    (1, 30, "01", "初級編"),
    (31, 60, "02", "中上級編"),
    (61, 80, "03", "よく使う表現_Part1"),
    (81, 100, "04", "よく使う表現_Part2"),
    (101, 120, "05", "よく使う表現_Part3"),
)
ALL_SUBDECKS: tuple[str, ...] = tuple(
    f"{DECK_NAME}::{code} {label.replace('_', ' ')}" for _, _, code, label in SECTIONS
)

JOB_ID_RE = re.compile(r"\A[0-9a-f]{12}\Z")
OUTPUT_FILENAME_RE = re.compile(r"^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}\.md$")
RESPONSE_HEADING_RE = re.compile(r"(?m)^## Response[ \t]*$")
TARGET_RE = re.compile(
    r"(?m)^[ \t]*(?:[-*][ \t]+)?\*\*\s*ターゲット\s*[（(]\s*ATSU\s*#\s*(\d+)\s*[）)]\s*(?:[:：]\s*\*\*|\*\*\s*[:：]?)"
)
ANKI_PAIR_LINE_RE = re.compile(r"^[ \t]*(?:[-*][ \t]+)?ANKI_PAIR:[ \t]*(\[.*\])[ \t]*$")
AUTO_STAMP_RE = re.compile(r"<!--\s*tutor-atsu-sha256:([0-9a-f]{64})\s*-->$")
PERSONAL_HEADER_RE = re.compile(r"<br><br><b>([^<]+)</b><br>")


@dataclass(frozen=True)
class SourceConfig:
    job_id: str
    label: str = DEFAULT_LABEL
EXPRESSION_LINE_RE = re.compile(
    r"^\s*(\d+)\.\s+\*\*(.+?)\*\*(?:\s*[—–]\s*|\s+-\s+)(.+?)\s*$"
)
PDF_SUFFIX_RE = re.compile(r"\s*\(PDF\s+p\.?\s*[^)]+\)\s*$")


@dataclass(frozen=True)
class ExpressionEntry:
    number: int
    front: str
    back: str


@dataclass(frozen=True)
class SyncResult:
    added_numbers: tuple[int, ...] = ()
    updated_numbers: tuple[int, ...] = ()
    skipped_existing: tuple[int, ...] = ()
    missing_references: tuple[int, ...] = ()
    notetype_missing: bool = False


def tag_for_number(num: int) -> str:
    if not (MIN_ATSU_NUM <= num <= MAX_ATSU_NUM):
        raise ValueError(f"ATSU number out of range: {num}")
    return f"{TAG_PREFIX}{num:03d}"


def _section_for_number(num: int) -> tuple[str, str]:
    for lo, hi, code, label in SECTIONS:
        if lo <= num <= hi:
            return code, label
    raise ValueError(f"ATSU number out of range: {num}")


def section_tag_for_number(num: int) -> str:
    _, label = _section_for_number(num)
    return f"Tutor::教材::{label}"


def subdeck_for_number(num: int) -> str:
    code, label = _section_for_number(num)
    return f"{DECK_NAME}::{code} {label.replace('_', ' ')}"


def is_enabled(base_dir: str | Path | None) -> bool:
    if not base_dir:
        return False
    return (Path(base_dir) / ENABLE_FILENAME).is_file()


def _parse_pair(value: Any) -> tuple[str, str] | None:
    if not isinstance(value, list) or len(value) != 2:
        return None
    if not all(isinstance(part, str) for part in value):
        return None
    first = " ".join(value[0].splitlines()).strip()
    second = " ".join(value[1].splitlines()).strip()
    if not first or not second:
        return None
    return first, second


def extract_targets_and_pairs_from_markdown(
    text: str,
) -> tuple[list[int], dict[int, list[tuple[str, str]]]]:
    normalized = text.replace("\r\n", "\n").replace("\r", "\n")
    matches = list(RESPONSE_HEADING_RE.finditer(normalized))
    if not matches:
        return [], {}
    tail = normalized[matches[-1].end() :]
    numbers: list[int] = []
    seen: set[int] = set()
    pairs_by_num: dict[int, list[tuple[str, str]]] = {}
    current_num: int | None = None
    for line in tail.splitlines():
        target_match = TARGET_RE.match(line)
        if target_match:
            num = int(target_match.group(1))
            if MIN_ATSU_NUM <= num <= MAX_ATSU_NUM:
                current_num = num
                if num not in seen:
                    seen.add(num)
                    numbers.append(num)
            else:
                current_num = None
            continue
        if current_num is None:
            continue
        pair_match = ANKI_PAIR_LINE_RE.match(line)
        if not pair_match:
            continue
        try:
            parsed_json = json.loads(pair_match.group(1))
        except ValueError:
            continue
        pair = _parse_pair(parsed_json)
        if pair is not None:
            pairs_by_num.setdefault(current_num, []).append(pair)
    return numbers, pairs_by_num


def extract_target_numbers_from_markdown(text: str) -> list[int]:
    numbers, _ = extract_targets_and_pairs_from_markdown(text)
    return numbers


def collect_cron_data(
    output_dir: Path,
) -> tuple[list[int], dict[int, list[tuple[str, str]]]]:
    if not output_dir.is_dir():
        return [], {}
    numbers: list[int] = []
    seen: set[int] = set()
    per_file_pairs: list[dict[int, list[tuple[str, str]]]] = []
    entries = sorted(
        (p for p in output_dir.iterdir() if OUTPUT_FILENAME_RE.match(p.name) and p.is_file()),
        key=lambda p: p.name,
    )
    for path in entries:
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        file_nums, file_pairs = extract_targets_and_pairs_from_markdown(content)
        for num in file_nums:
            if num not in seen:
                seen.add(num)
                numbers.append(num)
        if file_pairs:
            per_file_pairs.append(file_pairs)

    cron_pairs: dict[int, list[tuple[str, str]]] = {}
    for file_pairs in reversed(per_file_pairs):
        for num, pairs in file_pairs.items():
            cron_pairs.setdefault(num, []).extend(pairs)
    return numbers, cron_pairs


def collect_target_numbers(output_dir: Path) -> list[int]:
    numbers, _ = collect_cron_data(output_dir)
    return numbers


def parse_expressions_reference(text: str) -> dict[int, ExpressionEntry]:
    entries: dict[int, ExpressionEntry] = {}
    for line in text.replace("\r\n", "\n").replace("\r", "\n").splitlines():
        match = EXPRESSION_LINE_RE.match(line)
        if not match:
            continue
        num = int(match.group(1))
        if not (MIN_ATSU_NUM <= num <= MAX_ATSU_NUM):
            continue
        front = match.group(2).strip()
        back = PDF_SUFFIX_RE.sub("", match.group(3)).strip()
        if not front or not back:
            continue
        entries[num] = ExpressionEntry(number=num, front=front, back=back)
    return entries


def find_basic_notetype(col: Any) -> dict[str, Any] | None:
    candidates: list[dict[str, Any]] = []
    for model in col.models.all():
        if model.get("type", 0) != 0:
            continue
        if len(model.get("flds", ())) != 2:
            continue
        if len(model.get("tmpls", ())) != 1:
            continue
        candidates.append(model)

    if not candidates:
        return None

    def rank(model: dict[str, Any]) -> tuple[int, str] | None:
        name = str(model.get("name", ""))
        lower = name.casefold()
        fld_names = tuple(str(f.get("name", "")).strip().casefold() for f in model["flds"])
        is_basic_name = lower.startswith("basic") or name.startswith("基本")
        has_basic_fields = fld_names in (("front", "back"), ("表面", "裏面"))

        if name in ("Basic", "基本"):
            return (0, name)
        if is_basic_name and has_basic_fields:
            return (1, name)
        if has_basic_fields:
            return (2, name)
        if is_basic_name:
            return (3, name)
        return None

    ranked = [(r, m) for m in candidates if (r := rank(m)) is not None]
    if not ranked:
        return None
    ranked.sort(key=lambda item: item[0])
    return ranked[0][1]


def load_ja_translations(path: Path) -> dict[int, tuple[str, str]]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(raw, dict):
        return {}
    translations: dict[int, tuple[str, str]] = {}
    for key, value in raw.items():
        if not isinstance(key, str) or not key.strip().isdigit():
            continue
        num = int(key.strip())
        if not (MIN_ATSU_NUM <= num <= MAX_ATSU_NUM):
            continue
        if not isinstance(value, list) or len(value) != 2:
            continue
        if not all(isinstance(part, str) for part in value):
            continue
        meaning, example_ja = value[0].strip(), value[1].strip()
        if meaning and example_ja:
            translations[num] = (meaning, example_ja)
    return translations


def load_source_config(path: Path) -> SourceConfig | None:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    if not isinstance(raw, dict):
        return None
    job_id = raw.get("job_id")
    if not isinstance(job_id, str) or not JOB_ID_RE.fullmatch(job_id):
        return None
    if "label" not in raw or raw["label"] is None:
        label = DEFAULT_LABEL
    else:
        raw_label = raw["label"]
        if not isinstance(raw_label, str):
            return None
        label = " ".join(raw_label.splitlines()).strip()
        if not label:
            return None
    return SourceConfig(job_id=job_id, label=label)


def load_personal_pairs(path: Path) -> dict[int, list[tuple[str, str]]]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(raw, dict):
        return {}
    result: dict[int, list[tuple[str, str]]] = {}
    for key, items in raw.items():
        if not isinstance(key, str) or not key.strip().isdigit():
            continue
        num = int(key.strip())
        if not (MIN_ATSU_NUM <= num <= MAX_ATSU_NUM) or not isinstance(items, list):
            continue
        pairs = [p for item in items if (p := _parse_pair(item)) is not None]
        if pairs:
            result[num] = pairs
    return result


def format_front(entry: ExpressionEntry) -> str:
    return html.escape(entry.front, quote=False)


def format_back(entry: ExpressionEntry, translation: tuple[str, str] | None = None) -> str:
    example_html = html.escape(entry.back, quote=False)
    if translation is None:
        return example_html
    meaning_html = html.escape(translation[0], quote=False)
    example_ja_html = html.escape(translation[1], quote=False)
    return f"<b>{meaning_html}</b><br><br>{example_html}<br>{example_ja_html}"


def _back_checksum(front_html: str, body_html: str) -> str:
    return hashlib.sha256(f"{front_html}\n\0\n{body_html}".encode("utf-8")).hexdigest()


def _stamp_back(front_html: str, body_html: str) -> str:
    return f"{body_html}<!-- tutor-atsu-sha256:{_back_checksum(front_html, body_html)} -->"


def _personal_header(label: str) -> str:
    return f"<br><br><b>{html.escape(label, quote=False)}</b><br>"


def _compose_body(
    base_html: str,
    pairs_html: list[tuple[str, str]],
    personal_header: str,
) -> str:
    if not pairs_html:
        return base_html
    personal_html = "<br><br>".join(f"{en}<br>{ja}" for en, ja in pairs_html)
    return f"{base_html}{personal_header}{personal_html}"


def _merge_html_pairs(
    incoming_raw: list[tuple[str, str]],
    existing_html: list[tuple[str, str]],
) -> list[tuple[str, str]]:
    merged: list[tuple[str, str]] = []
    seen: set[str] = set()
    candidates = [
        (html.escape(en, quote=False), html.escape(ja, quote=False))
        for en, ja in incoming_raw
    ] + existing_html
    for en_h, ja_h in candidates:
        key = en_h.casefold()
        if key in seen:
            continue
        seen.add(key)
        merged.append((en_h, ja_h))
        if len(merged) >= MAX_PERSONAL_PAIRS:
            break
    return merged


def _parse_auto_body(
    note_front: str,
    note_back: str,
    entry: ExpressionEntry,
    translation: tuple[str, str] | None,
    personal_header: str,
) -> tuple[str, list[tuple[str, str]]] | None:
    if note_front != format_front(entry):
        return None
    stamp_match = AUTO_STAMP_RE.search(note_back)
    if stamp_match is not None:
        body = note_back[: stamp_match.start()]
        if _back_checksum(note_front, body) != stamp_match.group(1):
            return None
    else:
        legacy_en = format_back(entry, None)
        legacy_ja = format_back(entry, translation) if translation is not None else None
        if note_back == legacy_en or (legacy_ja is not None and note_back == legacy_ja):
            body = note_back
        else:
            return None

    if personal_header in body:
        base_part, personal_part = body.split(personal_header, 1)
    else:
        header_match = PERSONAL_HEADER_RE.search(body)
        if header_match is None:
            return body, []
        base_part = body[: header_match.start()]
        personal_part = body[header_match.end() :]

    pairs_html: list[tuple[str, str]] = []
    for chunk in personal_part.split("<br><br>"):
        if "<br>" in chunk:
            en_h, ja_h = chunk.split("<br>", 1)
            if en_h and ja_h:
                pairs_html.append((en_h, ja_h))
    return base_part, pairs_html


def sync_tutor_atsu(
    col: Any,
    *,
    cron_dir: Path | None = None,
    translations_path: Path | None = None,
    source_path: Path | None = None,
) -> SyncResult:
    trans_path = (
        translations_path
        if translations_path is not None
        else Path.home() / DEFAULT_TRANSLATIONS_REL
    )
    src_path = source_path if source_path is not None else trans_path.with_name("source.json")
    source = load_source_config(src_path)
    if source is None:
        return SyncResult()

    base_cron = cron_dir if cron_dir is not None else Path.home() / DEFAULT_CRON_DIR_REL
    target_numbers, cron_pairs = collect_cron_data(base_cron / OUTPUT_DIR_REL / source.job_id)
    if not target_numbers:
        return SyncResult()

    personal_header = _personal_header(source.label)
    subdeck_ids = {name: col.decks.id(name) for name in ALL_SUBDECKS}

    translations = load_ja_translations(trans_path)
    personal_pairs = load_personal_pairs(trans_path.with_name("personal.json"))

    missing_numbers: list[int] = []
    existing_candidates: list[tuple[int, Any]] = []
    skipped_existing: list[int] = []
    for num in target_numbers:
        nids = col.find_notes(f"tag:{tag_for_number(num)}")
        if not nids:
            missing_numbers.append(num)
        elif len(nids) == 1:
            existing_candidates.append((num, nids[0]))
        else:
            skipped_existing.append(num)

    if not missing_numbers and not existing_candidates:
        return SyncResult(skipped_existing=tuple(skipped_existing))

    ref_path = base_cron / REFERENCES_REL
    try:
        ref_text = ref_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return SyncResult(
            skipped_existing=tuple([*skipped_existing, *(num for num, _ in existing_candidates)]),
            missing_references=tuple(missing_numbers),
        )

    expressions = parse_expressions_reference(ref_text)

    updated: list[int] = []
    for num, nid in existing_candidates:
        entry = expressions.get(num)
        if entry is None:
            skipped_existing.append(num)
            continue
        note = col.get_note(nid)
        cards = note.cards()
        target_deck = subdeck_for_number(num)
        target_did = subdeck_ids[target_deck]
        if not cards or any(col.decks.name(c.did) not in (DECK_NAME, target_deck) for c in cards):
            skipped_existing.append(num)
            continue
        if len(note.fields) < 2:
            skipped_existing.append(num)
            continue
        parsed = _parse_auto_body(
            note.fields[0],
            note.fields[1],
            entry,
            translations.get(num),
            personal_header,
        )
        if parsed is None:
            skipped_existing.append(num)
            continue

        existing_base, existing_pairs_html = parsed
        desired_base = (
            format_back(entry, translations[num]) if num in translations else existing_base
        )
        incoming_raw = [*cron_pairs.get(num, ()), *personal_pairs.get(num, ())]
        merged_pairs = _merge_html_pairs(incoming_raw, existing_pairs_html)
        desired_back = _stamp_back(
            format_front(entry),
            _compose_body(desired_base, merged_pairs, personal_header),
        )

        section_tag = section_tag_for_number(num)
        needs_tag = all(t.casefold() != section_tag.casefold() for t in note.tags)
        needs_note_update = (note.fields[1] != desired_back) or needs_tag
        needs_deck_move = any(c.did != target_did for c in cards)

        if needs_note_update:
            note.fields[1] = desired_back
            if needs_tag:
                note.tags.append(section_tag)
            col.update_note(note)
        if needs_deck_move:
            col.set_deck([c.id for c in cards], target_did)

        if needs_note_update or needs_deck_move:
            updated.append(num)
        else:
            skipped_existing.append(num)

    resolvable = [num for num in missing_numbers if num in expressions]
    missing_refs = [num for num in missing_numbers if num not in expressions]
    if not resolvable:
        return SyncResult(
            updated_numbers=tuple(updated),
            skipped_existing=tuple(skipped_existing),
            missing_references=tuple(missing_refs),
        )

    notetype = find_basic_notetype(col)
    if notetype is None:
        return SyncResult(
            updated_numbers=tuple(updated),
            skipped_existing=tuple(skipped_existing),
            missing_references=tuple(missing_refs),
            notetype_missing=True,
        )

    added: list[int] = []
    for num in resolvable:
        entry = expressions[num]
        front_html = format_front(entry)
        base_html = format_back(entry, translations.get(num))
        incoming_raw = [*cron_pairs.get(num, ()), *personal_pairs.get(num, ())]
        pairs_html = _merge_html_pairs(incoming_raw, [])
        note = col.new_note(notetype)
        note.fields[0] = front_html
        note.fields[1] = _stamp_back(
            front_html,
            _compose_body(base_html, pairs_html, personal_header),
        )
        note.tags = [tag_for_number(num), section_tag_for_number(num)]
        col.add_note(note, subdeck_ids[subdeck_for_number(num)])
        added.append(num)

    return SyncResult(
        added_numbers=tuple(added),
        updated_numbers=tuple(updated),
        skipped_existing=tuple(skipped_existing),
        missing_references=tuple(missing_refs),
    )
