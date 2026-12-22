from datetime import UTC, date, datetime, timedelta

import pytest

MACROS = {"protein": 150, "net_carbs": 200, "fat": 70}


def today():
    return datetime.now(UTC).date()


def put_goal(client, start=None, **changes):
    return client.put("/v1/goals", json=MACROS | {"start_date": (start or today()).isoformat()} | changes)


def goal_on(client, day):
    return client.get(f"/v1/days/{day}").json()["goal"]


def test_calories_follow_the_macros(client):
    assert put_goal(client).json() == {"start_date": today().isoformat(), "kcal": 2030} | MACROS
    assert put_goal(client, protein=155).json()["kcal"] == 2050


def test_the_last_change_of_a_day_wins(client):
    put_goal(client)
    put_goal(client, protein=155)
    goals = client.get("/v1/goals").json()
    assert [(goal["protein"], goal["kcal"]) for goal in goals] == [(155, 2050)]


@pytest.mark.parametrize("offset", [-2, 2])
def test_start_date_is_near_today(client, offset):
    assert put_goal(client, today() + timedelta(days=offset)).status_code == 422
    assert client.get("/v1/goals").json() == []


def test_past_days_keep_their_goal(client):
    yesterday, tomorrow = today() - timedelta(days=1), today() + timedelta(days=1)
    assert goal_on(client, today()) is None
    put_goal(client, tomorrow, protein=160)
    put_goal(client, yesterday)
    assert [goal["start_date"] for goal in client.get("/v1/goals").json()] == [
        yesterday.isoformat(), tomorrow.isoformat(),
    ]
    assert goal_on(client, date(2000, 1, 1))["protein"] == 150  # before the first goal
    assert goal_on(client, today())["protein"] == 150
    assert goal_on(client, tomorrow)["protein"] == 160
    period = client.get("/v1/days", params={"from": yesterday.isoformat(), "to": tomorrow.isoformat()})
    assert [day["goal"]["protein"] for day in period.json()] == [150, 150, 160]


def test_goals_and_profile_belong_to_their_account(client, other_client):
    put_goal(client)
    client.put("/v1/profile", json={"birth_date": "1990-05-01", "height_cm": 180, "sex": "male"})
    assert other_client.get("/v1/goals").json() == []
    assert goal_on(other_client, today()) is None
    assert other_client.get("/v1/profile").status_code == 404
    put_goal(other_client, protein=90)
    assert client.get("/v1/goals").json()[0]["protein"] == 150


def test_profile(client):
    answer = client.get("/v1/profile")
    assert (answer.status_code, answer.json()) == (404, {"detail": "Profil à compléter."})
    body = {"birth_date": "1990-05-01", "height_cm": 180.5, "sex": "unspecified"}
    assert client.put("/v1/profile", json=body).json() == body
    body["height_cm"] = 181
    assert client.put("/v1/profile", json=body).status_code == 200
    assert client.get("/v1/profile").json() == body


def birthday(age, days_later=0):
    day = today()
    if (day.month, day.day) == (2, 29):
        day = day.replace(day=28)
    return day.replace(year=day.year - age) + timedelta(days=days_later)


@pytest.mark.parametrize(
    ("birth_date", "status"),
    [(birthday(10), 200), (birthday(10, 1), 422), (birthday(121, 1), 200), (birthday(121), 422)],
)
def test_age_between_10_and_120(client, birth_date, status):
    body = {"birth_date": birth_date.isoformat(), "height_cm": 170, "sex": "female"}
    assert client.put("/v1/profile", json=body).status_code == status
