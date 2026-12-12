import os

import gi

gi.require_version("ECal", "2.0")
gi.require_version("EDataServer", "1.2")
gi.require_version("ICalGLib", "3.0")

from gi.repository import ECal, EDataServer, GLib, ICalGLib

import canvas
import gradescope
import main

NO_WAIT_FOR_CONNECTED = 0xFFFFFFFF
UPDATED = (
    ICalGLib.PropertyKind.SUMMARY_PROPERTY,
    ICalGLib.PropertyKind.DUE_PROPERTY,
    ICalGLib.PropertyKind.STATUS_PROPERTY,
)


def task_list(name):
    registry = EDataServer.SourceRegistry.new_sync(None)
    for source in registry.list_enabled(EDataServer.SOURCE_EXTENSION_TASK_LIST):
        if source.get_display_name() == name:
            return ECal.Client.connect_sync(source, ECal.ClientSourceType.TASKS, NO_WAIT_FOR_CONNECTED, None)
    raise RuntimeError(f"No enabled Evolution task list named {name!r}")


def sync_todos(client, todos):
    for todo in todos:
        local = ICalGLib.Component.new_from_string(todo.to_ical().decode())
        uid = local.get_uid()
        try:
            _, server = client.get_object_sync(uid, None, None)
        except GLib.Error as e:
            if (e.domain, e.code) != ("e-cal-client-error-quark", ECal.ClientError.OBJECT_NOT_FOUND):
                raise
            client.create_object_sync(local, ECal.OperationFlags.NONE, None)
            print(f"created {uid} {local.get_summary()!r}")
            continue
        for kind in UPDATED:
            while (old := server.get_first_property(kind)) is not None:
                server.remove_property(old)
            if (new := local.get_first_property(kind)) is not None:
                server.add_property(new.clone())
        client.modify_object_sync(server, ECal.ObjModType.THIS, ECal.OperationFlags.NONE, None)
        print(f"updated {uid} {local.get_summary()!r}")


todo_lists = []
for name, source in (("gradescope", gradescope), ("canvas", canvas)):
    try:
        todo_lists.append(source.sync())
    except Exception as e:
        todo_lists.append([main._make_failure_todo(name, e)])

sync_todos(task_list(os.environ["EVOLUTION_TASK_LIST"]), main._merge_by_uid(todo_lists))
