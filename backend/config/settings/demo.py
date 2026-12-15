"""A public demo server, such as the course hand-in: production's settings
and checks, with the sandbox platforms and purchases on.

Only YouTube has a real adapter, and no Google Play billing exists yet (Phase
3), so on production settings nobody could try the other platforms or change
plan. This is not a production server: without YOUTUBE_CLIENT_ID, which it
must not have yet (docs/API.md §4.2, Known limit), its posts never leave it.
"""

import os

# Production refuses the sandboxes: they are turned on after its checks.
for _sandbox in ("BILLING_SANDBOX", "PLATFORMS_SANDBOX"):
    os.environ.pop(_sandbox, None)

from config.settings.prod import *  # noqa: E402

BILLING_SANDBOX = True
PLATFORMS_SANDBOX = True
