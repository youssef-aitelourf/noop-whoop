import datetime as dt
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

Meal = Literal["breakfast", "lunch", "dinner", "snack"]
Source = Literal["ciqual", "off", "custom"]
Grams = Annotated[float, Field(gt=0, le=5000, allow_inf_nan=False)]
Quantity = Annotated[float, Field(gt=0, le=10000, allow_inf_nan=False)]
FoodId = Annotated[str, Field(pattern=r"^(ciqual|off|custom):[0-9A-Za-z_-]{1,40}$")]
Label = Annotated[str, Field(min_length=1, max_length=60)]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid")


Password = Annotated[str, Field(min_length=1, max_length=1024)]
Email = Annotated[str, Field(min_length=3, max_length=254)]
Code = Annotated[str, Field(min_length=1, max_length=40)]
DeviceName = Annotated[str, Field(max_length=60)]


class Credentials(Input):
    email: Email
    password: Password
    device: DeviceName | None = None


class Registration(Credentials):
    invitation: Code


class Recovery(Credentials):
    """`password` is the new one."""

    recovery_code: Code


class Session(BaseModel):
    token: str
    expires_at: str
    email: str


class NewSession(Session):
    """Shown once: the server keeps a fingerprint only."""

    recovery_code: str


class RecoveryCode(BaseModel):
    recovery_code: str


class PasswordCheck(Input):
    password: Password


class PasswordChange(Input):
    current_password: Password
    password: Password


class Device(BaseModel):
    id: str
    name: str | None
    created_at: str
    last_seen_at: str | None
    current: bool


class Account(BaseModel):
    email: str
    created_at: str
    owner: bool
    has_recovery_code: bool
    devices: list[Device]


class Invitation(BaseModel):
    code: str
    created_at: str
    expires_at: str


class Person(BaseModel):
    id: str
    email: str
    created_at: str
    disabled: bool


class Portion(BaseModel):
    label: str
    grams: float


class Nutrients(BaseModel):
    kcal: float = 0
    protein: float = 0
    net_carbs: float = 0
    fat: float = 0
    alcohol: float = 0


class Food(Nutrients):
    """Nutrients are for 100 g, or for 100 ml when `unit` is "ml"."""

    id: str
    source: Source
    name: str
    brand: str | None = None
    unit: Literal["g", "ml"] = "g"
    grams_per_ml: float = 1.0
    portions: list[Portion] = []


Amount = Annotated[float, Field(ge=0, le=100, allow_inf_nan=False)]


class CustomFoodIn(Input):
    """A product added by hand. Nutrients are for 100 g, or for 100 ml when `unit` is "ml"."""

    id: UUID
    name: Annotated[str, Field(min_length=1, max_length=120)]
    brand: Annotated[str, Field(min_length=1, max_length=80)] | None = None
    unit: Literal["g", "ml"] = "g"
    kcal: Annotated[float, Field(ge=0, le=1000, allow_inf_nan=False)]
    protein: Amount
    net_carbs: Amount
    fat: Amount
    alcohol: Amount = 0
    portion_label: Label | None = None
    portion_grams: Grams | None = None
    barcode: Annotated[str, Field(pattern=r"^\d{8,14}$")] | None = None


class EntryIn(Input):
    id: UUID
    date: dt.date
    meal: Meal
    eaten_at: dt.datetime
    food_id: FoodId
    quantity: Quantity
    portion_label: Label
    grams: Grams


class EntryPatch(Input):
    date: dt.date | None = None
    meal: Meal | None = None
    eaten_at: dt.datetime | None = None
    quantity: Quantity | None = None
    portion_label: Label | None = None
    grams: Grams | None = None


class Entry(BaseModel):
    id: UUID
    date: dt.date
    meal: Meal
    eaten_at: dt.datetime
    created_at: dt.datetime
    food_id: str
    food_name: str
    brand: str | None
    source: Source
    quantity: float
    portion_label: str
    grams: float
    nutrients: Nutrients
    per_100: Nutrients


class GoalIn(Input):
    protein: Annotated[float, Field(ge=0, le=1000, allow_inf_nan=False)]
    net_carbs: Annotated[float, Field(ge=0, le=1500, allow_inf_nan=False)]
    fat: Annotated[float, Field(ge=0, le=1000, allow_inf_nan=False)]
    start_date: dt.date


class Goal(BaseModel):
    start_date: dt.date
    protein: float
    net_carbs: float
    fat: float
    kcal: float


class Profile(Input):
    birth_date: dt.date
    height_cm: Annotated[float, Field(ge=100, le=250, allow_inf_nan=False)]
    sex: Literal["male", "female", "unspecified"]


class Day(BaseModel):
    date: dt.date
    entries: list[Entry]
    totals: Nutrients
    goal: Goal | None


class DayTotals(BaseModel):
    date: dt.date
    totals: Nutrients
    goal: Goal | None
    entry_count: int


class RecentFood(BaseModel):
    food: Food
    quantity: float
    portion_label: str
    grams: float
