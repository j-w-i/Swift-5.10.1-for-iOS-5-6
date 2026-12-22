"""Select the armv7 slice of a possibly fat Mach-O image for audits that parse a thin ARM32 image.

Thin input passes through unchanged, so each audit stays responsible for rejecting formats it does
not understand. Fat containers are validated and unwrapped by macho_slices, which never falls back
to another architecture.
"""
from macho_slices import FAT_FORMATS, arm32_slice


def select_armv7(data):
    """Return the armv7 slice of `data`, or `data` unchanged if it is already thin."""
    return arm32_slice(data, 'armv7') if data[:4] in FAT_FORMATS else data
