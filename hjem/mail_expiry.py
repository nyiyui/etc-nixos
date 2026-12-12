import base64
import email
import fcntl
import html
import os
import re
import sys
from contextlib import contextmanager
from datetime import date, timedelta
from email import policy
from urllib.parse import unquote

import gi

gi.require_version("Camel", "1.2")
gi.require_version("EDataServer", "1.2")

from gi.repository import Camel, EDataServer, Gio, GLib

BATCH = 20
MODEL = os.path.expanduser("~/.var/models/qwen3-8b")
DEVICE = "NPU"
DATA = os.path.join(os.environ["XDG_DATA_HOME"], "mail-expiry")
CACHE = os.path.join(os.environ["XDG_CACHE_HOME"], "mail-expiry")
DATES = os.path.join(DATA, "dates.txt")
PREVIEW = 600
LABEL = "archive-after/"

HELP = """# STATUS DATE ACCOUNT UID [PREVIEW]  (PREVIEW is base64: From, Subject, start of the body)
# ? = proposed, decide with mail-expiry-pick.fish
# y = archive once DATE has passed and the message is read, n = never archive, a = archived
# mail-expiry-archive also tags y/n messages archive-after/DATE or archive-after/never on the server (display only).
"""


@contextmanager
def locked():
    os.makedirs(DATA, exist_ok=True)
    with open(os.path.join(DATA, "lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def read_lines():
    try:
        with open(DATES) as f:
            return f.read().splitlines()
    except FileNotFoundError:
        return HELP.splitlines()


def write_lines(lines):
    with open(DATES + ".tmp", "w") as f:
        f.write("\n".join(lines) + "\n")
    os.replace(DATES + ".tmp", DATES)


def parse(line):
    fields = line.split(" ")
    if line.startswith("#") or len(fields) < 4:
        return None
    return fields


def clean(text):
    return re.sub(r"\s+", " ", str(text or "")).strip()


class Session(Camel.Session):
    def __init__(self, registry):
        super().__init__(
            user_data_dir=os.path.join(DATA, "camel"),
            user_cache_dir=os.path.join(CACHE, "camel"),
        )
        self.registry = registry
        self.credentials = EDataServer.SourceCredentialsProvider.new(registry)
        self.set_online(True)

    def credentials_source(self, service):
        source = self.registry.ref_source(service.get_uid())
        return self.credentials.ref_credentials_source(source) or source

    def do_authenticate_sync(self, service, mechanism, cancellable):
        try:
            ok, creds = self.credentials.lookup_sync(self.credentials_source(service), cancellable)
        except GLib.Error:
            ok, creds = False, None
        password = creds.get(EDataServer.SOURCE_CREDENTIAL_PASSWORD) if ok and creds else None
        if password:
            service.set_password(password)
        result = service.authenticate_sync(mechanism, cancellable)
        if result != Camel.AuthenticationResult.ACCEPTED:
            raise GLib.Error(f"{service.get_uid()}: authentication {result.value_nick}")
        return True

    def do_get_oauth2_access_token_sync(self, service, cancellable):
        return self.credentials_source(service).get_oauth2_access_token_sync(cancellable)


failures = []
modules = []


def accounts():
    os.makedirs(DATA, exist_ok=True)
    modules.append(
        EDataServer.Module.load_file(
            os.path.join(
                os.environ["EDS_EXTRA_PREFIXES"],
                "lib/evolution-data-server/registry-modules/module-microsoft365-backend.so",
            )
        )
    )
    Camel.init(os.path.join(DATA, "camel"), False)
    Camel.provider_init()
    EDataServer.SourceCamel.register_types()
    registry = EDataServer.SourceRegistry.new_sync(None)
    session = Session(registry)
    for source in registry.list_enabled(EDataServer.SOURCE_EXTENSION_MAIL_ACCOUNT):
        uid = source.get_uid()
        account = source.get_extension(EDataServer.SOURCE_EXTENSION_MAIL_ACCOUNT)
        backend = account.get_backend_name()
        if uid in ("local", "vfolder") or backend in (None, "none"):
            continue
        try:
            store = session.add_service(uid, backend, Camel.ProviderType.STORE)
        except GLib.Error as e:
            print(f"{uid} ({source.get_display_name()}): skipping, {e.message}", file=sys.stderr)
            continue
        extension = source.get_extension(EDataServer.SourceCamel.get_extension_name(backend))
        settings = extension.get_settings()
        collection = registry.find_extension(source, EDataServer.SOURCE_EXTENSION_COLLECTION)
        if isinstance(settings, Camel.NetworkSettings) and not settings.get_user() and collection:
            settings.set_user(collection.get_extension(EDataServer.SOURCE_EXTENSION_AUTHENTICATION).get_user())
        store.set_settings(settings)
        try:
            if isinstance(store, Camel.OfflineStore):
                store.set_online_sync(True, None)
            store.connect_sync(None)
            store.get_folder_info_sync(None, Camel.StoreGetFolderInfoFlags.RECURSIVE | Camel.StoreGetFolderInfoFlags.REFRESH, None)
        except GLib.Error as e:
            print(f"{uid} ({source.get_display_name()}): cannot connect: {e.message}", file=sys.stderr)
            failures.append(uid)
            continue
        yield source, account, store
        store.disconnect_sync(True, None)


def open_inbox(store):
    name = store.get_inbox_folder_sync(None).get_full_name()
    return store.get_folder_sync(name, Camel.StoreGetFolderFlags(0), None)


def label(inbox, marks):
    for uid, mark in marks.items():
        info = inbox.get_message_info(uid)
        if info is None:
            continue
        flags = info.dup_user_flags()
        old = [flags.get(i) for i in range(flags.get_length())] if flags else []
        for name in old:
            if name.startswith(LABEL) and name != mark:
                info.set_user_flag(name, False)
        info.set_user_flag(mark, True)
    inbox.synchronize_sync(False, None)


def archive_folder(source, account, store):
    match = re.fullmatch(r"folder://([^/]+)/(.+)", account.dup_archive_folder() or "")
    if not match or unquote(match[1]) != source.get_uid():
        print(f"{source.get_uid()}: no archive folder on this account", file=sys.stderr)
        return None
    return store.get_folder_sync(unquote(match[2]), Camel.StoreGetFolderFlags(0), None)


def body_lines(msg):
    part = msg.get_body(preferencelist=("plain", "html"))
    if part is None:
        return ""
    body = part.get_content()
    if part.get_content_type() == "text/html":
        body = re.sub(r"(?s)<(script|style).*?</\1>", " ", body)
        body = re.sub(r"(?i)<br\s*/?>|</(p|div|li|tr|h[1-6])>", "\n", body)
        body = html.unescape(re.sub(r"<[^>]+>", " ", body))
    lines = [re.sub(r"[ \t]+", " ", line).strip() for line in body.splitlines()]
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()


def body_text(msg):
    # 6000 chars is ~1500-3000 tokens, well under the NPU's 4096-token MAX_PROMPT_LEN with the system prompt.
    return clean(body_lines(msg))[:6000]


def preview(msg):
    text = f"From: {clean(msg['From'])}\nSubject: {clean(msg['Subject'])}\n\n{body_lines(msg)[:PREVIEW]}"
    return base64.b64encode(text.encode()).decode()


def message_text(msg):
    headers = "\n".join(f"{h}: {msg[h]}" for h in ("From", "To", "Cc", "Subject", "Date", "List-Id") if msg[h])
    return f"{headers}\n\n{body_text(msg)}"


def system_prompt(sent):
    monday = sent - timedelta(days=sent.weekday())
    weeks = {-1: "last week", 0: "this week", 1: "next week", 2: "the week after"}
    calendar = "\n".join(
        f"{label}: " + ", ".join(f"{d:%a %Y-%m-%d}" for d in (monday + timedelta(weeks=w, days=i) for i in range(7)))
        for w, label in weeks.items()
    )
    return f"""This email was sent on {sent:%A %Y-%m-%d}. Resolve relative dates like "this Wednesday" with this calendar (weeks start on Monday):
{calendar}

You read an email and decide the date after which it is no longer relevant and can be archived.
- A daily digest or newsletter for a day: that day.
- An announcement for a weekly event or a week's schedule: the Sunday ending that week.
- An event, appointment or deadline: the day it happens.
- Anything else, or when no date is obviously correct (personal mail, receipts, account notices, ongoing discussions): NONE.
Reply with only the date as YYYY-MM-DD, or NONE."""


def propose(pipe, msg):
    import openvino_genai as ov_genai

    try:
        sent = msg["Date"].datetime.date()
    except (AttributeError, TypeError, ValueError):
        sent = date.today()
    gen = pipe.get_generation_config()
    gen.max_new_tokens = 4096
    history = ov_genai.ChatHistory()
    history.append({"role": "system", "content": system_prompt(sent)})
    history.append({"role": "user", "content": message_text(msg)})
    raw = str(pipe.generate(history, gen))
    answer = raw.rpartition("</think>")[2]
    subject = clean(msg["Subject"])
    print(f"{subject!r} sent {sent}: model said {answer.strip()!r}", file=sys.stderr)
    match = re.search(r"\d{4}-\d{2}-\d{2}", answer)
    try:
        return date.fromisoformat(match[0]) if match else None
    except ValueError:
        return None


def classify():
    with locked():
        pending = {(p[2], p[3]) for p in map(parse, read_lines()) if p}
    pipe = None
    done = 0
    for source, _, store in accounts():
        account_uid = source.get_uid()
        inbox = store.get_inbox_folder_sync(None)
        inbox.refresh_info_sync(None)
        _, all_uids = inbox.search_sync("(match-all #t)", None)
        uids = [u for u in all_uids if (account_uid, u) not in pending]
        print(f"{account_uid}: {len(uids)} of {len(all_uids)} inbox messages are new", file=sys.stderr)
        uids.sort(key=lambda u: inbox.get_message_info(u).get_date_received(), reverse=True)
        for uid in uids:
            if done >= BATCH:
                return
            out = Gio.MemoryOutputStream.new_resizable()
            inbox.get_message_sync(uid, None).write_to_output_stream_sync(out, None)
            out.close()
            msg = email.message_from_bytes(out.steal_as_bytes().get_data(), policy=policy.default)
            if pipe is None:
                import openvino_genai as ov_genai

                config = {"CACHE_DIR": os.path.join(CACHE, "ov-" + DEVICE.lower())}
                if DEVICE == "NPU":
                    config["MAX_PROMPT_LEN"] = 4096
                pipe = ov_genai.LLMPipeline(MODEL, DEVICE, **config)
            proposed = propose(pipe, msg)
            if proposed:
                fields = ["?", str(proposed), account_uid, uid, preview(msg)]
            else:
                fields = ["n", "-", account_uid, uid]
            line = " ".join(fields)
            print(line)
            with locked():
                lines = read_lines()
                if (account_uid, uid) not in {(p[2], p[3]) for p in map(parse, lines) if p}:
                    write_lines(lines + [line])
            done += 1


def archive():
    today = date.today()
    with locked():
        decided = {}
        for p in map(parse, read_lines()):
            if p and p[0] in ("y", "n"):
                decided.setdefault(p[2], {})[p[3]] = date.fromisoformat(p[1]) if p[0] == "y" else None
    archived = set()
    for source, account, store in accounts():
        account_uid = source.get_uid()
        todo = decided.get(account_uid)
        if not todo:
            continue
        inbox = open_inbox(store)
        inbox.refresh_info_sync(None)
        present = set(inbox.search_sync("(match-all #t)", None)[1])
        try:
            label(inbox, {u: LABEL + (str(day) if day else "never") for u, day in todo.items() if u in present})
        except GLib.Error as e:
            print(f"{account_uid}: cannot label: {e.message}", file=sys.stderr)
        due = [u for u, day in todo.items() if day and day < today]
        gone = [u for u in due if u not in present]
        due = [u for u in due if u in present and inbox.get_message_flags(u) & Camel.MessageFlags.SEEN]
        if due:
            dest = archive_folder(source, account, store)
            if dest is None:
                due = []
            else:
                inbox.transfer_messages_to_sync(due, dest, True, None)
                inbox.synchronize_sync(True, None)
                print(f"{account_uid}: archived {len(due)} to {dest.get_full_name()}")
        archived.update((account_uid, u) for u in due + gone)
    with locked():
        lines = read_lines()
        for i, line in enumerate(lines):
            p = parse(line)
            if p and p[0] == "y" and (p[2], p[3]) in archived:
                lines[i] = "a" + line[1:]
        write_lines(lines)


def check():
    for source, account, store in accounts():
        name = f"{source.get_uid()} ({source.get_display_name()}, {account.get_backend_name()})"
        try:
            inbox = store.get_inbox_folder_sync(None)
            inbox.refresh_info_sync(None)
            count = len(inbox.search_sync("(match-all #t)", None)[1])
            print(f"{name}: logged in, {count} inbox messages")
            dest = archive_folder(source, account, store)
            if dest is None:
                failures.append(source.get_uid())
            else:
                print(f"{name}: archive folder {dest.get_full_name()}")
        except GLib.Error as e:
            print(f"{name}: {e.message}", file=sys.stderr)
            failures.append(source.get_uid())


{"classify": classify, "archive": archive, "check": check}[sys.argv[1]]()
sys.exit(1 if failures else 0)
