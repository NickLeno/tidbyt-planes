"""
Applet: Planes Overhead
Summary: Shows aircraft flying near you
Description: Closest aircraft with route, altitude, distance and a direction arrow (adsb.lol / adsb.fi data).
"""

load("encoding/json.star", "json")
load("http.star", "http")
load("render.star", "render")
load("schema.star", "schema")

# Downtown Detroit as a fallback. Change lat/lng to your own spot.
DEFAULT_LOCATION = json.encode({
    "lat": "42.3314",
    "lng": "-83.0458",
    "locality": "Detroit, MI",
})
DEFAULT_RADIUS_NM = "20"
MAX_PLANES = 4

# The arrow points toward the plane. "Up" on the arrow is this compass direction:
# 0 = north, 90 = east, 180 = south, 270 = west.
# Set it to the way you face when you look at your Tidbyt.
FACING_DEG = 0

POINT_URLS = [
    "https://api.adsb.lol/v2/point/%s/%s/%s",
    "https://opendata.adsb.fi/api/v2/lat/%s/lon/%s/dist/%s",
]
ROUTE_URL = "https://api.adsb.lol/api/0/routeset"
HEADERS = {"User-Agent": "tidbyt-planes/1.0"}

YELLOW = "#ffd23f"
BLUE = "#7fd1ff"
GRAY = "#aaaaaa"
WHITE = "#ffffff"
ARROW_COLOR = "#ff8c42"

# Unit vectors (x right, y down) for compass headings every 15 degrees.
ARROW_VEC = [
    (0.000, -1.000),
    (0.259, -0.966),
    (0.500, -0.866),
    (0.707, -0.707),
    (0.866, -0.500),
    (0.966, -0.259),
    (1.000, 0.000),
    (0.966, 0.259),
    (0.866, 0.500),
    (0.707, 0.707),
    (0.500, 0.866),
    (0.259, 0.966),
    (0.000, 1.000),
    (-0.259, 0.966),
    (-0.500, 0.866),
    (-0.707, 0.707),
    (-0.866, 0.500),
    (-0.966, 0.259),
    (-1.000, 0.000),
    (-0.966, -0.259),
    (-0.866, -0.500),
    (-0.707, -0.707),
    (-0.500, -0.866),
    (-0.259, -0.966),
]

def main(config):
    loc = json.decode(config.get("location", DEFAULT_LOCATION))
    lat = str(loc["lat"])
    lng = str(loc["lng"])
    radius = config.get("radius", DEFAULT_RADIUS_NM)

    aircraft = None
    status = 0
    for url in POINT_URLS:
        rep = http.get(url % (lat, lng, radius), headers = HEADERS, ttl_seconds = 15)
        status = rep.status_code
        if status == 200:
            aircraft = rep.json().get("ac", [])
            break

    if aircraft == None:
        return message("API error %d" % status)

    # Only planes that are in the air and have a position.
    flying = []
    for a in aircraft:
        if a.get("lat") == None or a.get("lon") == None:
            continue
        if a.get("alt_baro") == "ground":
            continue
        flying.append(a)

    flying = sorted(flying, key = sort_key)[:MAX_PLANES]

    if len(flying) == 0:
        return message("No planes nearby")

    routes = lookup_routes(flying)
    frames = [plane_frame(a, routes.get(callsign_of(a))) for a in flying]

    return render.Root(
        delay = 3000,
        child = render.Animation(children = frames),
    )

def sort_key(a):
    d = a.get("dst")
    if d == None:
        return 9999
    return d

def callsign_of(a):
    return (a.get("flight") or a.get("r") or a.get("hex") or "?").strip()

def lookup_routes(planes):
    # Returns {callsign: (origin city, destination city)}; empty if unavailable.
    out = {}
    req = []
    for a in planes:
        flight = (a.get("flight") or "").strip()
        if flight:
            req.append({"callsign": flight, "lat": a["lat"], "lng": a["lon"]})
    if len(req) == 0:
        return out

    rep = http.post(ROUTE_URL, headers = HEADERS, json_body = {"planes": req})
    if rep.status_code != 200:
        return out

    data = rep.json()
    if type(data) == "dict":
        data = data.get("routes") or data.get("planes") or []
    if type(data) != "list":
        return out

    for r in data:
        if type(r) != "dict":
            continue
        if r.get("plausible") in [False, 0]:
            continue
        cs = (r.get("callsign") or "").strip()
        airports = r.get("_airports")
        if cs == "" or type(airports) != "list" or len(airports) < 2:
            continue
        origin = city_of(airports[0])
        dest = city_of(airports[len(airports) - 1])
        if origin != "" and dest != "":
            out[cs] = (origin, dest)
    return out

def city_of(ap):
    if type(ap) != "dict":
        return ""
    return str(ap.get("location") or ap.get("name") or ap.get("iata") or "")

def plane_frame(a, route):
    callsign = callsign_of(a)

    alt = a.get("alt_baro")
    if alt == None:
        alt_txt = "Alt ?"
    else:
        alt_txt = "%sft" % comma(int(alt))

    dst = a.get("dst")
    if dst != None:
        tenths = int(dst * 1.15078 * 10 + 0.5)
        dst_txt = "%d.%dmi" % (tenths // 10, tenths % 10)
    else:
        dst_txt = "--mi"

    if route != None:
        line2 = route[0][:16]
        line3 = "> " + route[1][:14]
        line2_color = BLUE
        line3_color = BLUE
    else:
        line2 = ("%s %s" % (a.get("t") or "", a.get("r") or "")).strip()
        if line2 == "":
            line2 = "Unknown aircraft"
        line3 = "Route unknown"
        line2_color = BLUE
        line3_color = GRAY

    return render.Column(
        children = [
            render.Row(
                expanded = True,
                main_align = "space_between",
                cross_align = "center",
                children = [
                    render.Text(content = callsign, font = "6x13", color = YELLOW),
                    arrow(a.get("dir")),
                ],
            ),
            render.Text(content = line2, font = "tom-thumb", color = line2_color),
            render.Text(content = line3, font = "tom-thumb", color = line3_color),
            render.Row(
                children = [
                    render.Text(content = alt_txt, font = "tom-thumb", color = WHITE),
                    render.Text(content = " " + dst_txt, font = "tom-thumb", color = GRAY),
                ],
            ),
        ],
    )

def pixel(x, y):
    return (max(0, min(12, int(x + 0.5))), max(0, min(12, int(y + 0.5))))

def arrow(bearing):
    # 13x13 arrow pointing toward the plane (bearing = compass degrees from you to the plane).
    base = render.Box(width = 13, height = 13)
    if bearing == None:
        return base

    k = int((int(bearing + 0.5) - FACING_DEG + 360) / 15.0 + 0.5) % 24
    d = ARROW_VEC[k]
    c = 6.0
    pts = {}

    # shaft
    for i in range(-10, 12):
        t = i / 2.0
        pts[pixel(c + d[0] * t, c + d[1] * t)] = 1

    # head
    tipx = c + d[0] * 6.0
    tipy = c + d[1] * 6.0
    for w in [ARROW_VEC[(k + 9) % 24], ARROW_VEC[(k + 15) % 24]]:
        for s in [1.0, 2.0, 3.0]:
            pts[pixel(tipx + w[0] * s, tipy + w[1] * s)] = 1

    children = [base]
    for p in pts:
        children.append(
            render.Padding(
                pad = (p[0], p[1], 0, 0),
                child = render.Box(width = 1, height = 1, color = ARROW_COLOR),
            ),
        )
    return render.Stack(children = children)

def comma(n):
    s = str(n)
    out = ""
    for i in range(len(s)):
        if i > 0 and (len(s) - i) % 3 == 0 and s[i - 1] != "-":
            out += ","
        out += s[i]
    return out

def message(text):
    return render.Root(
        child = render.Box(
            child = render.WrappedText(content = text, align = "center", color = BLUE),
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
