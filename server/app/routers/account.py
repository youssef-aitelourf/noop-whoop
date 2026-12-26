from fastapi import APIRouter, HTTPException

from app import accounts
from app.deps import OwnerDep, StoreDep, UserDep
from app.schemas import Account, Invitation, PasswordChange, PasswordCheck, Person, RecoveryCode

router = APIRouter(prefix="/v1", tags=["account"])


@router.get("/account")
def describe(user: UserDep, store: StoreDep) -> Account:
    return accounts.describe(store, user)


@router.post("/account/password", status_code=204)
def change_password(body: PasswordChange, user: UserDep, store: StoreDep) -> None:
    accounts.change_password(store, user, body.current_password, body.password)


@router.post("/account/recovery-code")
def replace_recovery_code(body: PasswordCheck, user: UserDep, store: StoreDep) -> RecoveryCode:
    accounts.confirm_password(store, user, body.password)
    return RecoveryCode(recovery_code=accounts.replace_recovery_code(store, user.id))


@router.delete("/account/devices/{device_id}", status_code=204)
def sign_out_device(device_id: str, user: UserDep, store: StoreDep) -> None:
    accounts.sign_out_device(store, user, device_id)


# Not DELETE, whose body some clients drop: the password must come with it.
@router.post("/account/delete", status_code=204)
def delete_account(body: PasswordCheck, user: UserDep, store: StoreDep) -> None:
    accounts.delete_account(store, user, body.password)


@router.get("/invitations")
def list_invitations(owner: OwnerDep, store: StoreDep) -> list[Invitation]:
    return accounts.list_invitations(store)


@router.post("/invitations", status_code=201)
def invite(owner: OwnerDep, store: StoreDep) -> Invitation:
    return accounts.invite(store, owner)


@router.delete("/invitations/{code}", status_code=204)
def cancel_invitation(code: str, owner: OwnerDep, store: StoreDep) -> None:
    accounts.cancel_invitation(store, code)


@router.get("/people")
def list_people(owner: OwnerDep, store: StoreDep) -> list[Person]:
    return accounts.list_people(store, owner)


@router.post("/people/{person_id}/disable", status_code=204)
def disable(person_id: str, owner: OwnerDep, store: StoreDep) -> None:
    accounts.set_access(store, owner, person_id, disabled=True)


@router.post("/people/{person_id}/enable", status_code=204)
def enable(person_id: str, owner: OwnerDep, store: StoreDep) -> None:
    accounts.set_access(store, owner, person_id, disabled=False)


@router.post("/people/{person_id}/recovery-code")
def help_person(person_id: str, owner: OwnerDep, store: StoreDep) -> RecoveryCode:
    if person_id == owner.id:
        raise HTTPException(409, "Utilise « Nouveau code de secours » dans ton compte.")
    return RecoveryCode(recovery_code=accounts.replace_recovery_code(store, person_id))
