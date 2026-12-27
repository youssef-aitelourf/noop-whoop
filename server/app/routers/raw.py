from typing import Annotated, Any

from fastapi import APIRouter, Depends, HTTPException, Path, Query, Request
from fastapi.responses import Response

from app.deps import UserDep
from app.raw_archive import Lane, RawArchive

router = APIRouter(prefix="/v1/raw", tags=["raw"])

Sha256 = Annotated[str, Path(pattern="^[0-9a-f]{64}$")]
# Until the year 2286, in milliseconds: also keeps the numbers within SQLite's range.
Milliseconds = Annotated[int, Query(ge=0, le=9_999_999_999_999)]


def get_archive(request: Request) -> RawArchive:
    return request.app.state.raw


ArchiveDep = Annotated[RawArchive, Depends(get_archive)]


async def raw_body(request: Request) -> bytes:
    return await request.body()


@router.put("/{sha256}", status_code=204)
def put_file(
    sha256: Sha256,
    lane: Lane,
    started_ms: Milliseconds,
    ended_ms: Milliseconds,
    records: Annotated[int, Query(ge=1, le=10_000_000)],
    content: Annotated[bytes, Depends(raw_body)],
    user: UserDep,
    archive: ArchiveDep,
) -> None:
    if not content:
        raise HTTPException(422, "Fichier vide.")
    archive.add(user.id, sha256, lane, started_ms, ended_ms, records, content)


@router.get("")
def list_files(
    user: UserDep,
    archive: ArchiveDep,
    after: Annotated[int, Query(ge=0, le=2**62)] = 0,
    limit: Annotated[int, Query(ge=1, le=1000)] = 500,
    lane: Lane | None = None,
) -> list[dict[str, Any]]:
    return archive.page(user.id, after, limit, lane)


@router.get("/summary")
def summary(user: UserDep, archive: ArchiveDep) -> list[dict[str, Any]]:
    return archive.summary(user.id)


@router.get("/{sha256}")
def get_file(sha256: Sha256, user: UserDep, archive: ArchiveDep) -> Response:
    return Response(archive.read(user.id, sha256), media_type="application/octet-stream")
