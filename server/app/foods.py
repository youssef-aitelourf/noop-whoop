import re
import sqlite3
import threading
import unicodedata
from collections import Counter
from functools import cached_property
from pathlib import Path
from typing import Protocol

from app.schemas import Food, Portion


class FoodSource(Protocol):
    def get(self, food_id: str) -> Food | None: ...

    def search(self, query: str, limit: int = 40) -> list[Food]: ...


class EmptyFoodSource:
    """Used while the food database is not installed."""

    def get(self, food_id: str) -> Food | None:
        return None

    def search(self, query: str, limit: int = 40) -> list[Food]:
        return []


MAX_QUERY_LENGTH = 100
MAX_QUERY_WORDS = 8
CANDIDATES = 400
# Ignored in queries and when comparing names: "yaourt a la grecque" reads "yaourt grecque".
STOPWORDS = frozenset("a au aux d de des du en et l la le les un une".split())
# What French adds to a word without changing it ("grec", "grecque"). "lait" + "ue" is another word.
ENDINGS = frozenset({"", "e", "he", "le", "ne", "te", "que"})
# English words commonly seen on French packaging, mapped to their French catalog equivalents.
WORD_SYNONYMS = {
    "crunchy": "croustillant",
    "chocolate": "chocolat",
    "oat": "avoine",
    "chicken": "poulet",
    "potato": "pomme terre",
}
# A number on its own ("5%", "1,5"). "b12" and "125g" stay words.
NUMBER = re.compile(r"(?<![\w.,])\d+(?:[.,]\d+)?(?![^\W_]|[.,]\d)")
# "2 oeufs" counts eggs: it says nothing about the food searched.
COUNT = re.compile(r"^\s*[1-9]\d?\s+(?=[^\W\d_])")
# Shorter words are too close to each other to be corrected safely.
CORRECTED_LENGTH = 5


def normalize(text: str) -> str:
    """Lower case, no accents, no punctuation, no plural ending. Used to build and to search."""
    text = unicodedata.normalize("NFKD", text.lower().replace("œ", "oe").replace("æ", "ae"))
    text = "".join(char for char in text if not unicodedata.combining(char))
    words = re.findall(r"[^\W_]+", text)
    return " ".join(word[:-1] if len(word) > 3 and word[-1] in "sx" else word for word in words)


def numbers(text: str) -> list[str]:
    return [number.replace(",", ".") for number in NUMBER.findall(text)]


def significant(words: list[str]) -> list[str]:
    return [word for word in words if word not in STOPWORDS] or words


def _same(word: str, query_word: str) -> bool:
    """The same word, give or take its ending."""
    return word.startswith(query_word) and word[len(query_word):] in ENDINGS


def _one_edit(first: str, second: str) -> bool:
    """One letter added, removed or replaced."""
    if first == second or abs(len(first) - len(second)) > 1:
        return False
    short, long = sorted((first, second), key=len)
    start = next((i for i, (a, b) in enumerate(zip(short, long)) if a != b), len(short))
    return short[start + (len(short) == len(long)):] == long[start + 1:]


def _kcal_incoherent(row: sqlite3.Row) -> bool:
    """True when an Open Food Facts product reports energy far from its 4/4/9/7 macro estimate (e.g. kJ as kcal)."""
    if row["source"] == "ciqual":
        return False
    macro_kcal = 4 * row["protein"] + 4 * row["net_carbs"] + 9 * row["fat"] + 7 * row["alcohol"]
    if macro_kcal <= 10:
        return False
    too_low = row["kcal"] < macro_kcal * 0.85 and (macro_kcal - row["kcal"]) > 8
    too_high = row["kcal"] > macro_kcal * 2.5 and (row["kcal"] - macro_kcal) > 100
    return too_low or too_high


def _query_variants(words: list[str]) -> list[list[str]]:
    """Canonical French culinary variants so everyday phrasing finds basic Ciqual/OFF foods."""
    variants: list[list[str]] = []
    # In French, "patate" (without "douce") means potato ("pomme de terre"), not sweet potato:
    # replace directly so "Patate douce" does not outrank "Pomme de terre".
    if "patate" in words and "douce" not in words:
        expanded: list[str] = []
        for w in words:
            expanded.extend(["pomme", "terre"] if w == "patate" else [w])
        return [expanded[:MAX_QUERY_WORDS]]
    # "poitrine de poulet" or fresh "blanc de poulet" maps to Ciqual "Poulet, filet".
    if "poulet" in words and ("poitrine" in words or "blanc" in words) and not {"tranche", "jambon"}.intersection(words):
        variants.append(["filet" if w in ("poitrine", "blanc") else w for w in words][:MAX_QUERY_WORDS])
    # Common English packaging terms -> French equivalents.
    if any(w in WORD_SYNONYMS for w in words):
        translated: list[str] = []
        for w in words:
            translated.extend(WORD_SYNONYMS[w].split() if w in WORD_SYNONYMS else [w])
        if translated != words:
            variants.append(translated[:MAX_QUERY_WORDS])
    variants.append(words)
    seen: set[tuple[str, ...]] = set()
    unique: list[list[str]] = []
    for variant in variants:
        key = tuple(variant)
        if key not in seen:
            seen.add(key)
            unique.append(variant)
    return unique


def _rank(row: sqlite3.Row, query: list[str], wanted: list[str]) -> tuple:
    """Sort key: the smaller, the better."""
    name = significant(row["search_text"].split())
    brand = significant(row["search_brand"].split())
    words = name + brand
    missing = sum(not any(word.startswith(q) for word in words) for q in query)
    inexact = sum(not any(_same(word, q) for word in words) for q in query)
    # The number as a whole: "5" is neither "15" nor the end of "1,5".
    absent = len(set(wanted) - set(numbers(f"{row['name']} {row['brand'] or ''}"))) if wanted else 0
    head = len(name) >= len(query) and all(map(_same, name, query))
    if head or (brand and all(word in query for word in brand)):
        match = 0
    elif name and _same(name[0], query[0]):
        match = 1
    elif all(any(_same(word, q) for word in name) for q in query):
        match = 2
    else:
        match = 3
    # Ciqual starts with the family ("Boeuf, steak haché"): a common food counts from any place.
    if match == 2 and row["source"] == "ciqual" and row["popularity"]:
        match = 1
    # A basic food whose name starts like the query comes before brand products; one that only
    # mentions the words further on does not. Then coherent kcal before corrupted OFF entries,
    # then the most common or the most scanned.
    return (missing, absent, inexact > 0, match >= 2, row["source"] != "ciqual", match,
            _kcal_incoherent(row), -row["popularity"], len(name), row["rowid"])


class SQLiteFoodSource:
    """Read-only access to the database made by `scripts/build_foods.py`."""

    def __init__(self, path: str | Path) -> None:
        self._uri = Path(path).resolve().as_uri() + "?mode=ro"
        self._local = threading.local()

    def _connection(self) -> sqlite3.Connection:
        # One connection per thread: FastAPI runs these calls in a thread pool.
        db = getattr(self._local, "db", None)
        if db is None:
            db = self._local.db = sqlite3.connect(self._uri, uri=True)
            db.row_factory = sqlite3.Row
        return db

    def _food(self, row: sqlite3.Row) -> Food:
        portions = self._connection().execute(
            "SELECT label, grams FROM portions WHERE food_id = ? ORDER BY position", (row["id"],)
        )
        values = {name: row[name] for name in Food.model_fields if name != "portions"}
        return Food(**values, portions=[Portion(**dict(portion)) for portion in portions])

    def get(self, food_id: str) -> Food | None:
        row = self._connection().execute("SELECT * FROM foods WHERE id = ?", (food_id,)).fetchone()
        return self._food(row) if row else None

    def search(self, query: str, limit: int = 40) -> list[Food]:
        query = COUNT.sub("", query[:MAX_QUERY_LENGTH])
        wanted = numbers(query)
        words = significant(normalize(NUMBER.sub(" ", query)).split())[:MAX_QUERY_WORDS]
        if not words:
            # Nothing but numbers: they are all there is to search.
            words, wanted = significant(normalize(query).split())[:MAX_QUERY_WORDS], []
        if len("".join(words + wanted)) < 2:
            return []
        if len(words) > 1:
            words = [word for word in words if len(word) > 1] or words
        corrected = [self._corrected(word) for word in words]
        rows = self._ranked(corrected, wanted)
        # What was typed stays findable, after the correction.
        if corrected != words:
            rows += self._ranked(words, wanted)
        results: list[Food] = []
        seen = set()
        for row in rows:
            # The same product is often scanned under several barcodes.
            key = (row["search_text"], row["search_brand"])
            if key in seen:
                continue
            seen.add(key)
            results.append(self._food(row))
            if len(results) >= limit:
                break
        return results

    @cached_property
    def _vocabulary(self) -> Counter[str]:
        """The words of the basic foods, with the number of foods that hold each one."""
        names = self._connection().execute("SELECT search_text FROM foods WHERE source = 'ciqual'")
        vocabulary = Counter(word for row in names for word in set(row["search_text"].split()))
        for word in WORD_SYNONYMS:
            vocabulary.setdefault(word, 0)
        return vocabulary

    def _corrected(self, word: str) -> str:
        """The word one typing mistake away, when no basic food nor brand is written like this one."""
        vocabulary = self._vocabulary
        if len(word) < CORRECTED_LENGTH or not word.isalpha() or any(known.startswith(word) for known in vocabulary):
            return word
        close = [known for known in vocabulary if _one_edit(word, known)]
        if not close or self._connection().execute(
            "SELECT 1 FROM foods_fts WHERE foods_fts MATCH ? LIMIT 1", (f'brand : "{word}"',)
        ).fetchone():
            return word
        return min(close, key=lambda known: (-vocabulary[known], known))

    def _ranked(self, words: list[str], wanted: list[str]) -> list[sqlite3.Row]:
        """Rows for these words, the best first. A missing number only moves a food down."""
        variants = _query_variants(words)
        rows: dict[int, sqlite3.Row] = {}
        for operator in (" AND ", " OR "):
            for variant in variants:
                # Asked with the numbers too: the foods that hold them may be far down the list.
                for held in [wanted, []] if wanted else [[]]:
                    for row in self._candidates(variant, operator, held):
                        rows[row["rowid"]] = row
            if rows:
                break
        return sorted(
            rows.values(),
            key=lambda row: min((_rank(row, variant, wanted), index) for index, variant in enumerate(variants)),
        )

    def _candidates(self, words: list[str], operator: str, wanted: list[str]) -> list[sqlite3.Row]:
        """A few hundred likely rows. Row ids follow popularity, so the first ones are the best."""
        # Words hold letters and digits only, and are quoted: no input reaches the FTS5 syntax.
        terms = [f'"{word}" *' for word in words]
        every = operator.join(terms)
        # Numbers are whole words, never the start of a longer one.
        exact = "".join(f' AND "{part}"' for number in wanted for part in number.split("."))
        matches = [every]
        matches += [f"(name : ^ {term}) AND ({every})" for term in terms]
        matches.append(operator.join(f"brand : {term}" for term in terms))
        rows = {}
        for match in matches:
            for row in self._connection().execute(
                """SELECT foods.rowid, foods.* FROM
                       (SELECT rowid FROM foods_fts WHERE foods_fts MATCH ? ORDER BY rowid LIMIT ?) AS found
                   JOIN foods ON foods.rowid = found.rowid""",
                (f"({match}){exact}" if exact else match, CANDIDATES),
            ):
                rows[row["rowid"]] = row
        return list(rows.values())


def open_food_source(path: str) -> FoodSource:
    return SQLiteFoodSource(path) if Path(path).is_file() else EmptyFoodSource()
