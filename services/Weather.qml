pragma Singleton

import QtQuick
import Quickshell
import qs.config

// Outside conditions, from Open-Meteo (no key needed). Where: the
// dashboard.weather.location setting; blank finds you by IP (ip-api.com), as
// Caelestia's shell does. Nothing is fetched until the dashboard asks
// (touch()), and then at most every refreshMinutes.
Singleton {
    id: root

    property bool loading: false
    property string error: ""
    property string place: ""
    property real lat: NaN
    property real lon: NaN

    // { temp, feels, humidity, pressure, wind, windDir, code, isDay }
    property var current: null
    // next 24 hours: [{ time, temp, rain }]  (rain: chance, %)
    property var hourly: []
    // today and the next five days: [{ date, code, max, min, rain, sunrise, sunset }]
    property var daily: []
    property date updated: new Date(0)

    readonly property bool hasData: current !== null
    readonly property bool fahrenheit: Config.dashboard.weather.fahrenheit
    readonly property string unit: fahrenheit ? "°F" : "°C"
    readonly property string speedUnit: fahrenheit ? "MPH" : "KM/H"
    readonly property string location: Config.dashboard.weather.location
    readonly property int refreshMs: Math.max(5, Config.dashboard.weather.refreshMinutes) * 60000

    property int generation: 0

    onLocationChanged: if (hasData || loading)
        refresh()
    onFahrenheitChanged: if (hasData || loading)
        refresh()

    // fetch if there's nothing yet, or it's gone stale
    function touch(): void {
        if (!loading && (!hasData || Date.now() - updated.getTime() > refreshMs))
            refresh();
    }

    function refresh(): void {
        loading = true;
        error = "";
        const gen = ++generation;
        locate(gen);
    }

    function fail(gen: int, message: string): void {
        if (gen !== generation)
            return;
        loading = false;
        error = message;
    }

    function get(url: string, gen: int, done: var): void {
        const xhr = new XMLHttpRequest();
        xhr.timeout = 12000;
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || gen !== root.generation)
                return;
            if (xhr.status !== 200)
                return root.fail(gen, xhr.status ? "LINK FAULT · HTTP " + xhr.status : "NO LINK");
            try {
                done(JSON.parse(xhr.responseText));
            } catch (e) {
                root.fail(gen, "GARBLED TELEMETRY");
            }
        };
        xhr.open("GET", url);
        xhr.send();
    }

    function locate(gen: int): void {
        const loc = location.trim();
        const coords = loc.match(/^(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)$/);
        if (coords) {
            lat = Number(coords[1]);
            lon = Number(coords[2]);
            place = `${lat.toFixed(2)}, ${lon.toFixed(2)}`;
            return forecast(gen);
        }
        if (loc) {
            return get("https://geocoding-api.open-meteo.com/v1/search?count=1&format=json&name=" + encodeURIComponent(loc), gen, r => {
                const hit = r.results?.[0];
                if (!hit)
                    return root.fail(gen, "LOCATION NOT FOUND");
                root.lat = hit.latitude;
                root.lon = hit.longitude;
                root.place = hit.name;
                root.forecast(gen);
            });
        }
        get("http://ip-api.com/json?fields=status,city,lat,lon", gen, r => {
            if (r.status !== "success")
                return root.fail(gen, "NO FIX ON LOCATION");
            root.lat = r.lat;
            root.lon = r.lon;
            root.place = r.city;
            root.forecast(gen);
        });
    }

    function forecast(gen: int): void {
        const url = "https://api.open-meteo.com/v1/forecast" + `?latitude=${lat}&longitude=${lon}` + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,pressure_msl,wind_speed_10m,wind_direction_10m,weather_code,is_day" + "&hourly=temperature_2m,precipitation_probability&forecast_hours=24" + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset&forecast_days=6" + "&timezone=auto" + (fahrenheit ? "&temperature_unit=fahrenheit&wind_speed_unit=mph" : "");
        get(url, gen, r => {
            const c = r.current;
            root.current = {
                temp: c.temperature_2m,
                feels: c.apparent_temperature,
                humidity: c.relative_humidity_2m,
                pressure: c.pressure_msl, // sea level, as barometers read
                wind: c.wind_speed_10m,
                windDir: c.wind_direction_10m,
                code: c.weather_code,
                isDay: c.is_day === 1
            };
            const h = r.hourly;
            root.hourly = h.time.map((t, i) => ({
                        time: new Date(t),
                        temp: h.temperature_2m[i],
                        rain: h.precipitation_probability?.[i] ?? 0
                    }));
            const d = r.daily;
            // date-only strings parse as UTC midnight; pin them to local
            root.daily = d.time.map((t, i) => ({
                        date: new Date(t + "T00:00"),
                        code: d.weather_code[i],
                        max: d.temperature_2m_max[i],
                        min: d.temperature_2m_min[i],
                        rain: d.precipitation_probability_max?.[i] ?? 0,
                        sunrise: new Date(d.sunrise[i]),
                        sunset: new Date(d.sunset[i])
                    }));
            root.updated = new Date();
            root.loading = false;
        });
    }

    // WMO weather code -> control-room legend and a Material Symbols icon
    function describe(code: int, isDay: bool): var {
        const day = isDay !== false;
        if (code === 0)
            return {
                text: "CLEAR",
                icon: day ? "clear_day" : "bedtime"
            };
        if (code <= 2)
            return {
                text: code === 1 ? "MAINLY CLEAR" : "PARTLY CLOUDY",
                icon: day ? "partly_cloudy_day" : "partly_cloudy_night"
            };
        if (code === 3)
            return {
                text: "OVERCAST",
                icon: "cloud"
            };
        if (code === 45 || code === 48)
            return {
                text: code === 48 ? "RIME FOG" : "FOG",
                icon: "foggy"
            };
        if (code >= 51 && code <= 57)
            return {
                text: code >= 56 ? "FREEZING DRIZZLE" : "DRIZZLE",
                icon: "rainy"
            };
        if (code >= 61 && code <= 67)
            return {
                text: code >= 66 ? "FREEZING RAIN" : code === 65 ? "HEAVY RAIN" : "RAIN",
                icon: "rainy"
            };
        if (code >= 71 && code <= 77)
            return {
                text: code === 75 ? "HEAVY SNOW" : code === 77 ? "SNOW GRAINS" : "SNOW",
                icon: "weather_snowy"
            };
        if (code >= 80 && code <= 82)
            return {
                text: "RAIN SHOWERS",
                icon: "rainy"
            };
        if (code === 85 || code === 86)
            return {
                text: "SNOW SHOWERS",
                icon: "weather_snowy"
            };
        if (code >= 95)
            return {
                text: code > 95 ? "THUNDERSTORM · HAIL" : "THUNDERSTORM",
                icon: "thunderstorm"
            };
        return {
            text: "UNKNOWN",
            icon: "help"
        };
    }

    // "NNE" from degrees
    function compass(deg: real): string {
        const pts = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];
        return pts[Math.round(((deg % 360) + 360) % 360 / 22.5) % 16];
    }
}
