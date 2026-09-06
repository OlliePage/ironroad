"""Weather, light and music (world contract §4.6, §2.5, §4.7): the per-day
weighted weather draw, the pure function from local hour and weather to
light rig, and the four integer music gains.
"""

from __future__ import annotations

from . import contract
from .biomes import u

__all__ = ["weather_for_day", "light_for_hour", "music_gains"]

_SKILL_INDEX: dict[str, int] = {skill_id: i for i, skill_id in enumerate(contract.SKILL_IDS)}


def weather_for_day(streams, levels, day: int) -> contract.WeatherState:
    """§4.6: `w[state] = 1000` for every state of this generator version's
    weather prefix (1.0.0: `contract.WEATHER_STATES`, all six); then
    `w[drizzle], w[rain], w[mist] += (u(endurance) + u(conditioning)) // 2`,
    `w[mist] += u(prayer) // 2`, `w[wind] += u(endurance) // 2`;
    `weather = draw_weighted("weather", w, day)`. The stream's `(seed, day)`
    key comes from `streams` already being seeded for this region and `day`
    being passed as the draw's ordinal.
    """
    weights = [1000] * len(contract.WEATHER_STATES)
    u_endurance = u(levels[_SKILL_INDEX["endurance"]])
    u_conditioning = u(levels[_SKILL_INDEX["conditioning"]])
    u_prayer = u(levels[_SKILL_INDEX["prayer"]])

    wet_bonus = (u_endurance + u_conditioning) // 2
    for state_id in ("drizzle", "rain", "mist"):
        idx = _weather_index(state_id)
        weights[idx] += wet_bonus
    weights[_weather_index("mist")] += u_prayer // 2
    weights[_weather_index("wind")] += u_endurance // 2

    idx = streams.draw_weighted("weather", weights, day)
    return contract.WEATHER_STATES[idx]


def _weather_index(state_id: str) -> int:
    for state in contract.WEATHER_STATES:
        if state.id == state_id:
            return state.ordinal
    raise KeyError(state_id)


def light_for_hour(hour: int, weather: str) -> str:
    """§2.5: a pure function of the device's local hour (`0..23`) and the
    day's weather id. `storm` replaces `dawn`, `day` and `dusk` when the
    weather is `rain`; it never replaces `night`.
    """
    if 5 <= hour < 8:
        base = "dawn"
    elif 8 <= hour < 17:
        base = "day"
    elif 17 <= hour < 20:
        base = "dusk"
    else:
        base = "night"
    if weather == "rain" and base != "night":
        return "storm"
    return base


def music_gains(levels) -> dict[str, int]:
    """§4.7, integers, per mille:

    `weight = max(150, mean(u(s) for s in skills #0-#9))`,
    `drone = max(150, u(prayer))`,
    `tempo = max(150, (u(endurance) + u(conditioning)) // 2)`,
    `air = max(150, u(flexibility))`.

    "mean" has no rounding rule of its own in the contract; per §8.2's
    "integer division `//` floors" this uses floor division (`sum // 10`),
    the same convention every other integer formula in the document uses.
    """
    lifting_u = [u(levels[i]) for i in range(10)]
    weight = max(150, sum(lifting_u) // len(lifting_u))
    drone = max(150, u(levels[_SKILL_INDEX["prayer"]]))
    tempo = max(150, (u(levels[_SKILL_INDEX["endurance"]]) + u(levels[_SKILL_INDEX["conditioning"]])) // 2)
    air = max(150, u(levels[_SKILL_INDEX["flexibility"]]))
    return {"weight": weight, "drone": drone, "tempo": tempo, "air": air}
