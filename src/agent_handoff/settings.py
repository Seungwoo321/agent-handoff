"""User-local secret settings; no plaintext fallback."""
import os
import sys
import warnings
from getpass import GetPassWarning, getpass

SERVICE = "agent-handoff"
KEY = "HANDOFF_DATABASE_URL"


def load_dsn():
    if value := os.getenv(KEY):
        return value
    try:
        import keyring
        return keyring.get_password(SERVICE, KEY)
    except Exception:
        return None


def save(value):
    from psycopg.conninfo import conninfo_to_dict
    from .cli import db_call
    import keyring
    parts = conninfo_to_dict(value)
    if parts.get("sslmode") != "verify-full" or not parts.get("host") or not parts.get("user"):
        raise ValueError("A limited-role DSN with host, user, and sslmode=verify-full is required.")
    db_call(value, "list", {"project": "agent-handoff-doctor"}, read_only=True)
    keyring.set_password(SERVICE, KEY, value)


def configure(gui=False, clear=False):
    if clear:
        import keyring
        keyring.delete_password(SERVICE, KEY)
        print("Agent Handoff credential cleared.")
        return 0
    if not gui:
        if not sys.stdin.isatty():
            raise ValueError("An interactive terminal is required.")
        with warnings.catch_warnings():
            warnings.simplefilter("error", GetPassWarning)
            save(getpass("Neon/PostgreSQL runtime connection string (hidden): ").strip())
        print("Connection checked and credential saved locally.")
        return 0
    import tkinter as tk
    from tkinter import ttk

    root = tk.Tk()
    root.title("Agent Handoff · Database settings")
    root.minsize(460, 160)
    frame = ttk.Frame(root, padding=18)
    frame.grid(sticky="nsew")
    root.columnconfigure(0, weight=1)
    frame.columnconfigure(0, weight=1)
    ttk.Label(frame, text="Neon / PostgreSQL runtime connection string").grid(sticky="w")
    field = ttk.Entry(frame, show="•")
    field.grid(sticky="ew", pady=8)
    status = tk.StringVar(value="Use a limited role and sslmode=verify-full.")
    ttk.Label(frame, textvariable=status, wraplength=430).grid(sticky="w")

    def apply():
        try:
            save(field.get().strip())
            field.delete(0, "end")
            status.set("Connection checked and saved to your local credential store.")
        except Exception:
            status.set("Could not connect or save. Verify role, TLS, and credential-store access.")

    ttk.Button(frame, text="Test and save", command=apply).grid(sticky="w", pady=10)
    field.focus()
    root.mainloop()
    return 0
