"""Windows event loop compatibility (local debug only, no-op on Linux containers)."""

import sys


def apply_windows_event_loop_policy() -> None:
    if sys.platform == "win32":
        import asyncio

        asyncio.set_event_loop_policy(asyncio.WindowsSelectorEventLoopPolicy())


apply_windows_event_loop_policy()
