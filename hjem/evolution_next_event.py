import json
import sys
from datetime import datetime, time, timedelta, timezone
from xml.sax.saxutils import escape

import gi

gi.require_version("EDataServer", "1.2")
gi.require_version("ECal", "2.0")

from gi.repository import ECal, EDataServer, GLib

NO_WAIT_FOR_CONNECTED = 0xFFFFFFFF


def to_local(t):
    if t.is_date() or t.is_floating():
        return datetime(
            t.get_year(), t.get_month(), t.get_day(), t.get_hour(), t.get_minute(), t.get_second()
        ).astimezone()
    epoch = t.as_timet_with_zone(t.get_timezone())
    return datetime.fromtimestamp(epoch, tz=timezone.utc).astimezone()


def collect(start, end):
    events = []

    def instance(icomp, instance_start, instance_end, user_data, cancellable):
        events.append(
            {
                "start": to_local(instance_start),
                "end": to_local(instance_end) if instance_end else None,
                "summary": icomp.get_summary() or "No title",
                "location": icomp.get_location(),
            }
        )
        return True

    registry = EDataServer.SourceRegistry.new_sync(None)
    for source in registry.list_enabled(EDataServer.SOURCE_EXTENSION_CALENDAR):
        try:
            client = ECal.Client.connect_sync(
                source, ECal.ClientSourceType.EVENTS, NO_WAIT_FOR_CONNECTED, None
            )
        except GLib.Error:
            continue
        client.generate_instances_sync(
            int(start.timestamp()), int(end.timestamp()), None, instance, None
        )
    return events


def render(events, now):
    tomorrow = now + timedelta(days=1)
    current = sorted(
        (e for e in events if e["start"] <= now and (e["end"] is None or e["end"] > now)),
        key=lambda e: e["start"],
    )
    upcoming = sorted((e for e in events if e["start"] > now), key=lambda e: e["start"])

    if not upcoming:
        return {"text": "📅", "tooltip": "No upcoming events", "class": "empty"}

    def format_time(d):
        if d.date() > now.date():
            return f"{d.hour + 24:02d}:{d.minute:02d}"
        return d.strftime("%H:%M")

    def format_range(e):
        start = format_time(e["start"])
        return f"{start}-{format_time(e['end'])}" if e["end"] else start

    def entry(e):
        line = f"{format_range(e)} {e['summary']}"
        return f"{line} @ {e['location']}" if e["location"] else line

    tooltip_entries = [entry(e) for e in current]
    if current:
        tooltip_entries.append("---")
    tooltip_entries += [entry(e) for e in upcoming if e["start"] < tomorrow]

    return {
        "text": escape(f"{format_range(upcoming[0])} {upcoming[0]['summary']}"),
        "tooltip": escape("\n".join(tooltip_entries)),
        "class": "upcoming",
    }


def main():
    now = datetime.now().astimezone()
    today = datetime.combine(now.date(), time.min).astimezone()
    try:
        events = collect(today, today + timedelta(days=2))
    except GLib.Error as error:
        print(json.dumps({"text": "📅", "tooltip": escape(error.message), "class": "error"}))
        return 1
    print(json.dumps(render(events, now)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
