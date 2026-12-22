from typing import Any

from fastapi import APIRouter
from fastapi.responses import JSONResponse

from app import backup
from app.backup import BackupBlock, BackupIn
from app.deps import StoreDep, UserDep

router = APIRouter(prefix="/v1", tags=["backup"])


@router.get("/backup")
def list_blocks(user: UserDep, store: StoreDep) -> list[dict[str, Any]]:
    return backup.list_blocks(store, user.id)


# `JSONResponse` sends the stored data as is: FastAPI's encoder would drop keys starting with "_sa".
@router.get("/backup/{block}")
def get_block(block: BackupBlock, user: UserDep, store: StoreDep) -> JSONResponse:
    return JSONResponse(backup.get_block(store, user.id, block))


@router.put("/backup/{block}", status_code=204)
def put_block(block: BackupBlock, body: BackupIn, user: UserDep, store: StoreDep, force: bool = False) -> None:
    backup.put_block(store, user.id, block, body, force)


@router.get("/export")
def export(user: UserDep, store: StoreDep) -> JSONResponse:
    return JSONResponse(
        backup.export_account(store, user.id, user.email),
        headers={"Content-Disposition": 'attachment; filename="noop-export.json"'},
    )
