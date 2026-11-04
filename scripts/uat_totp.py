"""RFC-6238 TOTP for the on-device UAT sign-in of staff accounts.

Why this exists: doctor/nurse/admin sign-in requires a real TOTP code, and the
secret must be READ from `auth.mfa_factors` -- never OCR'd off the emulator
screen, where 0/O and 1/l are ambiguous (memory `emulator-uat-input`).

Usage:
    python totp.py <BASE32_SECRET>

Prints the current 6-digit code and the seconds remaining in its window, so the
caller can avoid typing a code that expires mid-entry.
"""

import base64
import hashlib
import hmac
import struct
import sys
import time


def totp(secret_b32: str, step: int = 30, digits: int = 6) -> str:
    # Supabase stores the secret unpadded; base64.b32decode demands padding to a
    # multiple of 8, so pad rather than assume it is already aligned.
    s = secret_b32.strip().replace(" ", "").upper()
    s += "=" * (-len(s) % 8)
    key = base64.b32decode(s, casefold=True)
    counter = int(time.time()) // step
    digest = hmac.new(key, struct.pack(">Q", counter), hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    code = struct.unpack(">I", digest[offset:offset + 4])[0] & 0x7FFFFFFF
    return str(code % (10 ** digits)).zfill(digits)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: python totp.py <BASE32_SECRET>")
        raise SystemExit(2)
    remaining = 30 - (int(time.time()) % 30)
    print("CODE={0} VALID_FOR={1}s".format(totp(sys.argv[1]), remaining))
