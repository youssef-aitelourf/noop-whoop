from fastapi import APIRouter

from app import goals
from app.deps import StoreDep, UserDep
from app.schemas import Goal, GoalIn, Profile

router = APIRouter(prefix="/v1", tags=["goals"])


@router.get("/goals")
def list_goals(user: UserDep, store: StoreDep) -> list[Goal]:
    return goals.list_goals(store, user.id)


@router.put("/goals")
def set_goal(body: GoalIn, user: UserDep, store: StoreDep) -> Goal:
    return goals.set_goal(store, user.id, body)


@router.get("/profile")
def get_profile(user: UserDep, store: StoreDep) -> Profile:
    return goals.get_profile(store, user.id)


@router.put("/profile")
def set_profile(body: Profile, user: UserDep, store: StoreDep) -> Profile:
    return goals.set_profile(store, user.id, body)
