#!/usr/bin/env python3
"""Listing cache for spain-car-deals.

  cache.py check CARDS.jsonl   tag each card {url, price, km, year} as new / price_drop / price_up / unchanged, with an emoji,
                               and "times_shown": how many reports it has been in, counting today's
  cache.py save EVALUATED.jsonl  store evaluated listings (any fields, must have url, price, km; set reported=true on report rows)
  cache.py gone CARDS.jsonl    previously reported listings missing from today's cards
  cache.py market ROWS.jsonl   add "market_median" / "market_comps": median cash of the same model, year +-1, km +-25k
                               (today's rows plus the cache); median is null under 5 comparable cars
  cache.py selftest
"""
import glob
import json
import os
import statistics
import sys
import tempfile
from datetime import date

CACHE = os.path.expanduser(os.environ.get("SPAIN_CAR_CACHE", "~/.cache/spain-car-deals/listings.json"))
PRUNE_DAYS = 30
COMP_KM = 25000
COMP_MIN = 5
JUNK_PRICE = 3000
REPORTS = os.path.join(os.path.dirname(CACHE), "report-*.*")


def load():
    if not os.path.exists(CACHE):
        return {}
    with open(CACHE) as f:
        return json.load(f)


def store(cache):
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    tmp = CACHE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(cache, f, ensure_ascii=False, indent=1)
    os.replace(tmp, CACHE)


def read_jsonl(path):
    with open(path) as f:
        return [json.loads(line) for line in f if line.strip()]


EMOJI = {"new": "\U0001F195", "price_drop": "\U0001F4C9", "price_up": "\U0001F4C8", "unchanged": "\U0001F440", "gone": "\u274C"}


def same_car_elsewhere(card, cache):
    # cross-post = same km, close year, same make and same price; km alone matched unrelated cars and
    # financed-vs-cash prices across sites showed up as fake price drops
    km = card.get("km")
    if not km:
        return None
    return next((r for r in cache.values() if r.get("km") == km and r.get("price") == card.get("price")
                 and is_close_year(r.get("year"), card.get("year")) and same_make(r, card)), None)


def same_make(a, b):
    ma, mb = (str(x.get("model") or "").split()[:1] for x in (a, b))
    return not ma or not mb or ma[0].lower() == mb[0].lower()


def is_close_year(a, b):
    if not a or not b:
        return True
    # earlier runs stored years as "YYYY-MM" strings
    return abs(int(str(a)[:4]) - int(str(b)[:4])) <= 1


def as_euros(price):
    if isinstance(price, str):
        digits = "".join(ch for ch in price if ch.isdigit())
        return int(digits) if digits else None
    return price


def status_of(card, cached):
    # compare cash when both sides have it: sites switch the card price between financed and cash
    key = "cash" if cached.get("cash") and card.get("cash") else "price"
    old_price, new_price = as_euros(cached.get(key)), as_euros(card.get(key))
    if old_price is None or new_price is None or old_price == new_price:
        return "unchanged"
    return "price_drop" if new_price < old_price else "price_up"


def past_reports():
    reports = {}
    for path in glob.glob(REPORTS):
        day = os.path.basename(path)[len("report-"):].rsplit(".", 1)[0]
        if day == date.today().isoformat():
            continue
        with open(path, errors="ignore") as f:
            text = f.read()
        reports[day] = reports.get(day, "") + text
    return reports


def times_shown(urls, reports):
    return 1 + sum(any(u in text for u in urls if u) for text in reports.values())


def tag(card, cache, reports=None):
    reports = reports or {}
    cached = cache.get(card["url"]) or same_car_elsewhere(card, cache)
    if cached is None:
        return {**card, "status": "new", "emoji": EMOJI["new"], "times_shown": times_shown([card["url"]], reports)}
    card = {**card, "times_shown": times_shown([card["url"], cached.get("url")], reports)}
    status = status_of(card, cached)
    if status == "unchanged" and cached.get("km") == card.get("km"):
        return {**cached, **card, "status": status, "emoji": EMOJI[status]}
    return {**card, "status": status, "emoji": EMOJI[status], "old_price": cached.get("cash") or cached.get("price"), "old_km": cached.get("km")}


def cash_of(rec):
    return as_euros(rec.get("cash") or rec.get("price"))


def is_comparable(a, b):
    if not (a.get("year") and b.get("year") and a.get("km") and b.get("km")):
        return False
    is_same_model = str(a.get("model") or "").lower() == str(b.get("model") or "").lower()
    return is_same_model and is_close_year(a["year"], b["year"]) and abs(a["km"] - b["km"]) <= COMP_KM


def with_market(row, pool):
    prices = sorted(cash_of(r) for r in pool
                    if r.get("url") != row.get("url") and is_comparable(r, row) and (cash_of(r) or 0) >= JUNK_PRICE)
    median = statistics.median(prices) if len(prices) >= COMP_MIN else None
    return {**row, "market_median": median, "market_comps": len(prices)}


def market(path):
    rows = read_jsonl(path)
    pool = {**load(), **{r["url"]: r for r in rows}}.values()
    for row in rows:
        print(json.dumps(with_market(row, pool), ensure_ascii=False))


def gone(path):
    cache = load()
    seen_today = {c["url"] for c in read_jsonl(path)}
    for url, rec in cache.items():
        if rec.get("reported") and url not in seen_today:
            print(json.dumps({**rec, "status": "gone", "emoji": EMOJI["gone"]}, ensure_ascii=False))


def check(path):
    cache = load()
    reports = past_reports()
    for card in read_jsonl(path):
        print(json.dumps(tag(card, cache, reports), ensure_ascii=False))


def save(path):
    cache = load()
    today = date.today().isoformat()
    for rec in read_jsonl(path):
        rec.pop("status", None)
        first_seen = cache.get(rec["url"], {}).get("first_seen", today)
        cache[rec["url"]] = {**rec, "first_seen": first_seen, "last_seen": today}
    cutoff = date.today().toordinal() - PRUNE_DAYS
    cache = {u: r for u, r in cache.items() if date.fromisoformat(r["last_seen"]).toordinal() >= cutoff}
    store(cache)
    print(f"cached {len(cache)} listings")


def selftest():
    global CACHE
    with tempfile.TemporaryDirectory() as d:
        CACHE = os.path.join(d, "c.json")
        evaluated = os.path.join(d, "e.jsonl")
        with open(evaluated, "w") as f:
            f.write(json.dumps({"url": "a", "price": 100, "km": 5, "verdict": "good", "reported": True}) + "\n")
        save(evaluated)
        cache = load()
        assert tag({"url": "a", "price": 100, "km": 5}, cache)["status"] == "unchanged"
        assert tag({"url": "a", "price": 100, "km": 5}, cache)["verdict"] == "good"
        dropped = tag({"url": "a", "price": 90, "km": 5}, cache)
        assert dropped["status"] == "price_drop" and dropped["old_price"] == 100
        assert tag({"url": "a", "price": 110, "km": 5}, cache)["status"] == "price_up"
        assert status_of({"price": 90}, {"price": "100 EUR"}) == "price_drop"
        assert tag({"url": "b", "price": 1, "km": 1}, cache)["status"] == "new"
        # same car cross-posted on another site keeps its history instead of looking new
        assert tag({"url": "other-site", "price": 100, "km": 5}, cache)["status"] == "unchanged"
        assert tag({"url": "other-site", "price": 100, "km": 5, "year": 2021}, cache)["status"] == "unchanged"
        assert tag({"url": "other-site", "price": 90, "km": 5}, cache)["status"] == "new"
        assert tag({"url": "other-site", "price": 100, "km": 5, "model": "Kia Sportage"}, {"a": {**cache["a"], "model": "Toyota C-HR"}})["status"] == "new"
        assert is_close_year("2021-07", 2022) and not is_close_year("2019-01", 2022)
        # a car in two earlier reports (once under a cross-post URL) is on its 3rd showing today
        reports = {"2026-01-01": "see a here", "2026-01-02": "see other-site", "2026-01-03": "nothing"}
        assert tag({"url": "other-site", "price": 100, "km": 5}, cache, reports)["times_shown"] == 3
        assert tag({"url": "b", "price": 1, "km": 1}, cache, reports)["times_shown"] == 1
        pool = [{"url": f"c{i}", "model": "Toyota C-HR", "year": 2021, "km": 60000 + i, "cash": 20000} for i in range(5)]
        pool += [{"url": "old", "model": "Toyota C-HR", "year": 2019, "km": 125000, "cash": 12900},
                 {"url": "junk", "model": "Toyota C-HR", "year": 2021, "km": 60000, "cash": 332},
                 {"url": "kia", "model": "Kia Sportage", "year": 2021, "km": 60000, "cash": 9000}]
        newer = with_market({"url": "x", "model": "Toyota C-HR", "year": 2021, "km": 70000, "cash": 18990}, pool)
        assert newer["market_median"] == 20000 and newer["market_comps"] == 5
        older = with_market({"url": "y", "model": "Toyota C-HR", "year": 2019, "km": 125000, "cash": 12900}, pool)
        assert older["market_median"] is None and older["market_comps"] == 1
    print("selftest ok")


if __name__ == "__main__":
    cmd, *args = sys.argv[1:] or ["help"]
    {"check": check, "save": save, "gone": gone, "market": market, "selftest": selftest}.get(cmd, lambda *_: print(__doc__))(*args)
