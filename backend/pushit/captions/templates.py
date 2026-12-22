"""Caption variants from templates (spec F16): without a language model, or
for a variant it can't give (captions/writer.py).

Twin of fixtureCaptionVariant in lib/data/fake/fixtures/fixture_captions.dart,
so the app shows the same variants on the API as on fake data.
"""

from pushit.core.choices import Platform

# {base}: the caption, trimmed; {lower}: the same, first letter in lower case.
_TEMPLATES = {
    Platform.YOUTUBE: "{base}\n\n#shorts",
    Platform.INSTAGRAM: "{base} Save it for later.\n\n#reels #creator",
    Platform.TIKTOK: "POV: {lower} #fyp",
    Platform.FACEBOOK: "{base} What would you add?",
    Platform.THREADS: "Quick one: {lower}",
    Platform.LINKEDIN: "Behind the scenes: {lower}",
    Platform.BLUESKY: "New short: {lower}",
    Platform.X: "New short: {lower}",
}


def variant_for(platform: Platform, caption: str) -> str:
    """The caption goes in as a value, so braces in it are kept as they are."""
    base = caption.strip()
    return _TEMPLATES[platform].format(base=base, lower=base[:1].lower() + base[1:])
