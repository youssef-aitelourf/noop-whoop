import re
import sqlite3
import threading
import unicodedata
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


def normalize(text: str) -> str:
    """Lower case, no accents, no punctuation, no plural ending. Used to build and to search."""
    text = unicodedata.normalize("NFKD", text.lower().replace("œ", "oe").replace("æ", "ae"))
    text = "".join(char for char in text if not unicodedata.combining(char))
    words = re.findall(r"[^\W_]+", text)
    return " ".join(word[:-1] if len(word) > 3 and word[-1] in "sx" else word for word in words)


def significant(words: list[str]) -> list[str]:
    return [word for word in words if word not in STOPWORDS] or words


def _same(word: str, query_word: str) -> bool:
    """The same word, give or take its ending."""
    return word.startswith(query_word) and word[len(query_word):] in ENDINGS


def _rank(row: sqlite3.Row, query: list[str]) -> tuple:
    """Sort key: the smaller, the better."""
    name = significant(row["search_text"].split())
    brand = significant(row["search_brand"].split())
    words = name + brand
    missing = sum(not any(word.startswith(q) for word in words) for q in query)
    inexact = sum(not any(_same(word, q) for word in words) for q in query)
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
    # mentions the words further on does not. Then the most common or the most scanned.
    return (missing, inexact > 0, match >= 2, row["source"] != "ciqual", match,
            -row["popularity"], len(name), row["rowid"])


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
        normalized = normalize(query[:MAX_QUERY_LENGTH])
        words = significant(normalized.split())[:MAX_QUERY_WORDS]
        if len("".join(words)) < 2:
            return []
        if len(words) > 1:
            words = [word for word in words if len(word) > 1] or words
        rows = self._candidates(words, " AND ") or self._candidates(words, " OR ")
        results: list[Food] = []
        seen = set()
        for row in sorted(rows, key=lambda row: _rank(row, words)):
            # The same product is often scanned under several barcodes.
            key = (row["search_text"], row["search_brand"])
            if key in seen:
                continue
            seen.add(key)
            results.append(self._food(row))
            if len(results) >= limit:
                break
        return results

    def _candidates(self, words: list[str], operator: str) -> list[sqlite3.Row]:
        """A few hundred likely rows. Row ids follow popularity, so the first ones are the best."""
        # Words hold letters and digits only, and are quoted: no input reaches the FTS5 syntax.
        terms = [f'"{word}" *' for word in words]
        every = operator.join(terms)
        matches = [every]
        matches += [f"(name : ^ {term}) AND ({every})" for term in terms]
        matches.append(operator.join(f"brand : {term}" for term in terms))
        rows = {}
        for match in matches:
            for row in self._connection().execute(
                """SELECT foods.rowid, foods.* FROM
                       (SELECT rowid FROM foods_fts WHERE foods_fts MATCH ? ORDER BY rowid LIMIT ?) AS found
                   JOIN foods ON foods.rowid = found.rowid""",
                (match, CANDIDATES),
            ):
                rows[row["rowid"]] = row
        return list(rows.values())


def open_food_source(path: str) -> FoodSource:
    return SQLiteFoodSource(path) if Path(path).is_file() else EmptyFoodSource()
