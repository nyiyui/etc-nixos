import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

import gi

gi.require_version("EDataServer", "1.2")
gi.require_version("ECal", "2.0")
gi.require_version("ICalGLib", "3.0")

from gi.repository import ECal, EDataServer, GLib, ICalGLib

NO_WAIT_FOR_CONNECTED = 0xFFFFFFFF

# Status character written at the start of each line in the editor buffer.
# Tasks with no STATUS property are shown as "n".
STATUSES = {
    "n": ICalGLib.PropertyStatus.NEEDSACTION,  # needs action: not started yet
    "i": ICalGLib.PropertyStatus.INPROCESS,  # in process: being worked on
    "c": ICalGLib.PropertyStatus.COMPLETED,  # completed: also sets COMPLETED time and 100%
    "x": ICalGLib.PropertyStatus.CANCELLED,  # cancelled: hidden from future listings
}
STATUS_CHARS = {status: char for char, status in STATUSES.items()}

HELP = """# Change the first character of a line to change that task's status:
# n = needs action
# i = in process
# c = completed
# x = cancelled
#
# Removing a line leaves that task unchanged.

"""


def to_local(t):
    if t.is_date() or t.is_floating():
        return datetime(
            t.get_year(), t.get_month(), t.get_day(), t.get_hour(), t.get_minute(), t.get_second()
        ).astimezone()
    epoch = t.as_timet_with_zone(t.get_timezone())
    return datetime.fromtimestamp(epoch, tz=timezone.utc).astimezone()


now = datetime.now().astimezone()
registry = EDataServer.SourceRegistry.new_sync(None)
todos = []
for source in registry.list_enabled(EDataServer.SOURCE_EXTENSION_TASK_LIST):
    try:
        client = ECal.Client.connect_sync(
            source, ECal.ClientSourceType.TASKS, NO_WAIT_FOR_CONNECTED, None
        )
        _, comps = client.get_object_list_as_comps_sync("(not (is-completed?))", None)
    except GLib.Error:
        continue
    for comp in comps:
        if comp.get_status() == ICalGLib.PropertyStatus.CANCELLED:
            continue
        start = comp.get_dtstart()
        if start and to_local(start.get_value()) > now:
            continue
        due = comp.get_due()
        todos.append(
            (
                to_local(due.get_value()) if due else None,
                comp.get_summary().get_value() if comp.get_summary() else "No title",
                comp,
                client,
            )
        )

todos.sort(key=lambda t: (t[0] is None, t[0] or datetime.min.replace(tzinfo=timezone.utc)))

with tempfile.NamedTemporaryFile("w+", suffix=".todo") as f:
    f.write(HELP)
    for i, (due, summary, comp, _) in enumerate(todos, 1):
        char = STATUS_CHARS.get(comp.get_status(), "n")
        f.write(f"{char} {i:<3} {due.strftime('%Y-%m-%d %H:%M') if due else '-':16}  {summary}\n")
    f.flush()
    print(f"debug: wrote {len(todos)} tasks to {f.name}", file=sys.stderr)
    subprocess.run(["hx", f.name], check=True)
    with open(f.name) as edited:
        lines = edited.read().splitlines()

print(f"debug: read {len(lines)} lines back", file=sys.stderr)
changes = []
for line in lines:
    if not line.strip() or line.startswith("#"):
        continue
    print(f"debug: line {line!r}", file=sys.stderr)
    match = re.match(r"(\S)\s+(\d+)\s+(?:\d{4}-\d{2}-\d{2} \d{2}:\d{2}|-)\s+(.*)", line)
    if not match or match[1] not in STATUSES or not 1 <= int(match[2]) <= len(todos):
        sys.exit(f"invalid line, nothing changed: {line}")
    changes.append((todos[int(match[2]) - 1], STATUSES[match[1]], match[3].strip()))

for (_, summary, comp, client), status, new_summary in changes:
    old = comp.get_status()
    print(
        f"debug: {summary!r} -> {new_summary!r} uid={comp.get_id().get_uid()} old={old} new={status}",
        file=sys.stderr,
    )
    status_changed = old != status and not (
        status == ICalGLib.PropertyStatus.NEEDSACTION and old == ICalGLib.PropertyStatus.NONE
    )
    if not status_changed and new_summary == summary:
        print("debug:   unchanged, skipping", file=sys.stderr)
        continue
    if status_changed:
        comp.set_status(status)
        if status == ICalGLib.PropertyStatus.COMPLETED:
            comp.set_completed(
                ICalGLib.Time.new_current_with_zone(ICalGLib.Timezone.get_utc_timezone())
            )
            comp.set_percent_complete(100)
    if new_summary != summary:
        comp.set_summary(ECal.ComponentText.new(new_summary, None))
    comp.commit_sequence()
    print(f"debug:   sending:\n{comp.get_as_string()}", file=sys.stderr)
    client.modify_object_sync(comp.get_icalcomponent(), ECal.ObjModType.THIS, 0, None)
    print("debug:   modify_object_sync returned", file=sys.stderr)
    print(f"{STATUS_CHARS[status]} {new_summary}")
