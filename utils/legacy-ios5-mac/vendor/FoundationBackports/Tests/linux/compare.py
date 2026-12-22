#!/usr/bin/env python3
# Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
"""Compare the Core backports with swift-corelibs-foundation on generated input.

Usage: compare.py ORACLE DRIVER [COUNT] [SEED]

corelibs shares CFURLComponents and CFDateFormatter with Apple's CoreFoundation, but it is not current Apple
Foundation. The differences below are deliberate; the first three follow native macOS results recorded by
CoreParity.m and the Extras tests:
  * ';' in a path stays as written (corelibs escapes it and re-encodes the whole path);
  * "host:" keeps its empty port delimiter in `string`;
  * a URL with characters RFC 3986 does not allow is accepted and escaped, so only valid URLs are generated;
  * a Unicode host becomes punycode in `string`, so none is generated here (CoreBehavior.m covers it);
  * ICU's week numbers are off in 1582, the year its Gregorian calendar switches by default;
  * ICU guesses at some malformed dates: one-digit zone hours ("+5:30"), years that do not have four digits, signed
    seconds and fractions, and garbage where a layout starts with adjacent number fields. The backport returns nil or the plain
    reading; such input is not generated.
"""
import random
import re
import subprocess
import sys

oracle, driver = sys.argv[1:3]
count = int(sys.argv[3]) if len(sys.argv) > 3 else 20000
rng = random.Random(int(sys.argv[4]) if len(sys.argv) > 4 else 1)

UNRESERVED, SUB_DELIMS = "aZ09-._~", "!$&'()*+,="
INTERNET, FULL_DATE, FULL_TIME, FRACTION, SPACE, TIME, ZONE = 0x773, 0x113, 0x660, 0x800, 0x80, 0x20, 0x40


def escape(text):
    return "".join(chr(b) if 32 <= b < 127 and b != 92 else "\\%02x" % b for b in text.encode())


def encoded(extra, limit=6):
    """A valid percent-encoded component."""
    escapes = ["%41", "%2F", "%2f", "%26", "%3D", "%20", "%25", "%3a", "%40", "%23"]
    return "".join(rng.choice(escapes) if rng.random() < .2 else rng.choice(UNRESERVED + SUB_DELIMS + extra)
                   for _ in range(rng.randrange(limit)))


def raw():
    return "".join(rng.choice("aZ09-._~!$&'()*+,=:@/?#[]% \"<>^`{|}\\\u00e9\u2603") for _ in range(rng.randrange(8)))


def host():
    return rng.choice(["[::1]", "[2001:db8::1]", "[v1.a:b]", "127.0.0.1", "a.example", "A.Example", "", encoded("")])


def url():
    text = rng.choice(["http:", "https:", "file:", "x+1:", "A-b.c:", "mailto:", "", ""])
    if rng.random() < .75:
        text += "//"
        if rng.random() < .3:
            text += encoded("") + (":" + encoded("") if rng.random() < .6 else "") + "@"
        text += host() + (":" + rng.choice(["80", "0", "65536", "080"]) if rng.random() < .4 else "")
        text += rng.choice(["", "/", "/a/b", "/" + encoded(":@/"), "//x"])
    else:
        text += rng.choice(["", "/", "a/b", "/a:b", "./a:b", "a@b.c", "../x", encoded("@/")])
    if rng.random() < .5:
        text += "?" + rng.choice(["", "a=b", "&&", "=", "a==b", "a=+%2B&b;c",
                                  "&".join(encoded(":@/?;") for _ in range(rng.randrange(4)))])
    if rng.random() < .35:
        text += "#" + encoded(":@/?;")
    return text


def url_question():
    question = ["url", escape(url())]
    if rng.random() < .4:
        return question
    allowed = {"User": "", "Password": "", "Host": "", "Path": ":@/", "Query": ":@/?;", "Fragment": ":@/?;"}
    key = rng.choice(["scheme", "port", "queryItems", "percentEncodedQueryItems"] + [k.lower() for k in allowed] +
                     ["percentEncoded" + k for k in allowed])
    items = []
    if rng.random() < .08:
        value = "~"
    elif key == "scheme":
        value = rng.choice(["http", "x+1", "HTTPS"])
    elif key == "port":
        value = rng.choice(["0", "80", "65536"])
    elif key.endswith("Items"):
        value = "items"
        for _ in range(rng.randrange(4)):
            if key == "queryItems":
                name, item = raw(), raw()
            else:
                name, item = re.sub("[&=]", "", encoded(":@/?;")), encoded(":@/?;")
            items += [escape(name), "~" if rng.random() < .2 else escape(item)]
    elif key.startswith("percent"):
        value = escape(encoded(allowed[key[len("percentEncoded"):]]))
        if key == "percentEncodedPath":  # corelibs re-reads "a:b" as a scheme when asked for ranges
            first, slash, rest = value.partition("/")
            value = first.replace(":", "") + slash + rest
        if value == "~":  # means nil here
            value = ""
    elif key == "host":
        value = rng.choice([escape(raw().replace("\u00e9", "").replace("\u2603", "")), "[::1]", "::1", "[fe80::1%en0]"])
    else:
        value = escape(raw())
    return question + [key, value] + items


def layout():
    if rng.random() < .4:
        return rng.choice([INTERNET, INTERNET | FRACTION, INTERNET | SPACE, FULL_DATE, FULL_TIME, INTERNET & ~0x700,
                           0x115, 0x15, 0x111, 0x11, 0x105, INTERNET | 4, 0x775])
    while True:
        # corelibs drops the only field of a single-option layout.
        options = rng.randrange(4096)
        if bin(options).count("1") != 1:
            return options


def zone():
    return rng.choice([0, 19800, -25200, 20700, "America/New_York", "Europe/London", "Pacific/Auckland",
                       "Asia/Kolkata", "Africa/Monrovia", "Europe/Amsterdam"])


def format_question():
    seconds = rng.uniform(-6.2e10, 2.5e11) if rng.random() < .1 else rng.uniform(-3e9, 5e9)
    if rng.random() < .3:  # around a new year, where week years differ
        seconds = (rng.randrange(1900, 2100) - 1970) * 31556952 + rng.uniform(-1e6, 1e6)
    if 1581 < 1970 + seconds / 31556952 < 1584:
        seconds = -seconds
    return ["format", layout(), zone(), repr(seconds if rng.random() < .5 else float(int(seconds)))]


def mutate(text):
    position = rng.randrange(len(text))
    kind, character = rng.random(), rng.choice("0123456789 :-.TZ+")
    return text[:position] + ("" if kind < .3 else character) + text[position + (kind < .7):]


def is_guesswork(options, text):
    if re.search(r"[+-]\d?:", text) or re.search(r"[:.T] *-", text):
        return True
    return bool(options & 1) and not re.match(r" *\d{4}(?!\d)", text)


def parse_questions(questions, answers):
    result = []
    separated = {FULL_DATE, FULL_TIME, INTERNET, INTERNET | FRACTION, INTERNET | SPACE}
    for (_, options, name, _), text in zip(questions, answers):
        if options & 4 and not options & 1 and (options & INTERNET) != INTERNET:
            continue  # a week with no year: corelibs places W53 of 2000, which does not exist, in 2000
        if options & ZONE and text.endswith("Z") and rng.random() < .5:
            text = text[:-1] + rng.choice(["+05:30", "-0800", "+05", "GMT", "UTC+1", "+12:34:56", " Z", "UTC-0530", "GMT+05:30",
                                           "z", "Ztail", "+24:00", "+23:60"])
        if options in separated and rng.random() < .6:
            text = mutate(text)
            if not text or is_guesswork(options, text):
                continue
        result.append(["parse", options, name, text])
    return result


def ask(program, questions):
    text = "".join("\t".join(map(str, q)) + "\n" for q in questions)
    run = subprocess.run([program], input=text, text=True, capture_output=True)
    answers = run.stdout.split("\n")[:-1]
    if run.returncode or len(answers) != len(questions):
        where = questions[len(answers)] if len(answers) < len(questions) else ""
        raise SystemExit("%s stopped (exit %s) at %r\n%s" % (program, run.returncode, where, run.stderr[-500:]))
    return answers


def same(question, expected, actual):
    if question[0] == "parse" and "nil" not in (expected, actual) and not actual.startswith("raised"):
        return abs(float(expected) - float(actual)) < .0015
    return expected == actual


def compare(label, questions):
    expected, actual = ask(oracle, questions), ask(driver, questions)
    different = [row for row in zip(questions, expected, actual) if not same(*row)]
    print("%-7s %6d compared, %d different" % (label, len(questions), len(different)))
    for question, want, got in different[:10]:
        if question[0] == "url":
            pairs = [(w, g) for w, g in zip(want.split("\t"), got.split("\t")) if w != g]
            want, got = pairs[0] if pairs else (want, got)
        print("  %r\n    corelibs %s\n    backport %s" % (question, want, got))
    return len(different), expected


failures, _ = compare("url", [url_question() for _ in range(count)])
formats = [format_question() for _ in range(count)]
different, strings = compare("format", formats)
failures += different
failures += compare("parse", parse_questions(formats, strings))[0]
sys.exit(1 if failures else 0)
