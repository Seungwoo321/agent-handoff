"""Optional Claude settings transport; the CLI stays the primary interface."""
import os

from .cli import db_call, KNOWN_ERRORS
from .settings import load_dsn


def main():
    from mcp.server.fastmcp import FastMCP
    mcp = FastMCP("Agent Handoff")

    @mcp.tool()
    def handoff_get(project: str, task: str) -> dict:
        """Read one handoff task. Does not claim it or include lease secrets."""
        try:
            dsn = load_dsn()
            if not dsn:
                return {"error": "database_not_configured"}
            return db_call(dsn, "get", {"project": project, "task": task}, read_only=True)
        except Exception as exc:
            msg = getattr(getattr(exc, "diag", None), "message_primary", "")
            return {"error": msg if msg in KNOWN_ERRORS else "database_request_failed"}

    @mcp.tool()
    def handoff_list(project: str) -> dict:
        """List up to 30 recent tasks in one project."""
        try:
            dsn = load_dsn()
            if not dsn:
                return {"error": "database_not_configured"}
            return {"tasks": db_call(dsn, "list", {"project": project}, read_only=True)}
        except Exception:
            return {"error": "database_request_failed"}

    # An unsubstituted optional user option must not override a local credential.
    if os.getenv("HANDOFF_DATABASE_URL", "").startswith("${user_config."):
        os.environ.pop("HANDOFF_DATABASE_URL", None)
    mcp.run(transport="stdio")
