"""What users tells the apps above it, which it cannot import (docs/BACKEND.md §4)."""

from django.dispatch import Signal

# A new account, inside the transaction that created it. Arguments: user,
# and referral_code: the code the creator typed, possibly "".
user_joined = Signal()

# The creator proved they own the address: by the emailed link, or through
# Google. Inside the transaction that marked it. Argument: user.
email_verified = Signal()

# The creator signed out on a device. Arguments: user, and fcm_token: the
# device's push token, possibly "".
signed_out = Signal()
