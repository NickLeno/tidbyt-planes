"""
Applet: Planes Overhead
Summary: Shows aircraft flying near you
Description: Lists the closest aircraft using the free airplanes.live ADS-B API.
"""

load("encoding/json.star", "json")
load("http.star", "http")
load("render.star", "render")
load("schema.star", "schema")

DEFAULT_LOCATION = json.encode({
    "lat": "42.3314",
    "lng": "-83.0458",
    "locality": "Detroit, MI",
})
DEFAULT_RADIUS_NM = "20"
MAX_PLANES = 4

API_URL = "https://api.adsb.lol/v2/point/%s/%s/%s"

def main(config):
    loc = json.decode(config.get("location", DEFAULT_LOCATION))
    lat = str(loc["lat"])
    lng = str(loc["lng"])
    radius = config.get("radius", DEFAULT_RADIUS_NM)

    rep = http.get(API_URL % (lat, lng, radius), headers = {"User-Agent": "tidbyt-planes/1.0"}, ttl_seconds = 15)
    if rep.status_code != 200:
        return message("API error %d" % rep.status_code)

    aircraft = rep.json().get("ac", [])
    aircraft = [a for a in aircraft if a.get("lat") != None and a.get("lon") != None]
    aircraft = sorted(aircraft, key = lambda a: a.get("dst", 9999))[:MAX_PLANES]

    if len(aircraft) == 0:
        return message("No planes nearby")

    frames = [plane_frame(a) for a in aircraft]

    return render.Root(
        delay = 3000,
        child = render.Animation(children = frames),
    )

def plane_frame(a):
    callsign = (a.get("flight") or a.get("r") or a.get("hex", "?")).strip()
    ac_type = a.get("t", "")
    reg = a.get("r", "")

    alt = a.get("alt_baro")
    if alt == "ground":
        alt_txt = "On ground"
    elif alt == None:
        alt_txt = "Alt ?"
    else:
        alt_txt = "%s ft" % comma(int(alt))

    gs = a.get("gs")
    spd_txt = "%d kt" % int(gs) if gs != None else "-- kt"

    dst = a.get("dst")
    
    if dst != None:
        tenths = int(dst * 1.15078 * 10 + 0.5)
        dst_txt = "%d.%d mi" % (tenths // 10, tenths % 10)
    else:
        dst_txt = "-- mi"

    return render.Column(
        children = [
            render.Text(content = callsign, font = "6x13", color = "#ffd23f"),
            render.Text(content = "%s %s" % (ac_type, reg), font = "tom-thumb", color = "#7fd1ff"),
            render.Text(content = alt_txt, font = "tom-thumb"),
            render.Text(content = "%s  %s" % (spd_txt, dst_txt), font = "tom-thumb", color = "#aaaaaa"),
        ],
    )

def comma(n):
    s = str(n)
    out = ""
    for i in range(len(s)):
        if i > 0 and (len(s) - i) % 3 == 0:
            out += ","
        out += s[i]
    return out

def message(text):
    return render.Root(
        child = render.Box(
            child = render.WrappedText(content = text, align = "center", color = "#7fd1ff"),
        ),
    )

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Location(
                id = "location",
                name = "Location",
                desc = "Where to look for planes",
                icon = "locationDot",
            ),
            schema.Dropdown(
                id = "radius",
                name = "Radius",
                desc = "Search radius in nautical miles",
                icon = "circleDot",
                default = DEFAULT_RADIUS_NM,
                options = [
                    schema.Option(display = "10 nm", value = "10"),
                    schema.Option(display = "20 nm", value = "20"),
                    schema.Option(display = "40 nm", value = "40"),
                    schema.Option(display = "80 nm", value = "80"),
                ],
            ),
        ],
    )
