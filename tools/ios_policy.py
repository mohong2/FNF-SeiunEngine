#!/usr/bin/env python3
"""iOS IPA release policy.

v0.2.3 is the last release that publishes an iOS IPA. After that the iOS build
is skipped in the release workflow: too many bugs (unless someone is willing to
submit a PR to help fix them). The pause only covers release build/publish;
local `lime build ios` is unaffected.

Usage:
    python3 tools/ios_policy.py enabled <version>   # prints true / false
    python3 tools/ios_policy.py notice              # bilingual Markdown notice
    python3 tools/ios_policy.py short               # one-line bilingual reason
"""

import re
import sys

LAST_IPA_VERSION = "0.2.3"

NOTICE = """> [!NOTE]
> **iOS IPA 暂停发布 / iOS IPA publication paused**
>
> 由于 iOS 端 bug 太多，v0.2.3 之后暂时不再发布 IPA 安装包（除非有人愿意提 PR 帮我修）。
>
> The iOS build has too many bugs, so no IPA package is published for releases after v0.2.3 for now (unless someone is willing to submit a PR to help fix them)."""

SHORT = ("iOS IPA 自 v0.2.3 之后暂停发布：bug 太多，除非有人愿意提 PR 帮我修 / "
         "iOS IPA publication paused after v0.2.3: too many bugs unless someone is willing to submit a PR to help fix them")


def version_key(version):
    """Compare versions like 0.2.3 / 0.2.3hotfix / 0.2.4 / 0.10.0 naturally."""
    return tuple(
        (0, int(part)) if part.isdigit() else (1, part)
        for part in re.findall(r"\d+|[a-z]+", version.lower())
    )


def ipa_enabled(version):
    """True when this version should still build and publish an iOS IPA."""
    return version_key(version) <= version_key(LAST_IPA_VERSION)


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    command = argv[1]
    if command == "enabled":
        if len(argv) != 3:
            print("usage: ios_policy.py enabled <version>", file=sys.stderr)
            return 2
        print("true" if ipa_enabled(argv[2]) else "false")
        return 0
    if command == "notice":
        print(NOTICE)
        return 0
    if command == "short":
        print(SHORT)
        return 0
    print("unknown command: %s" % command, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
